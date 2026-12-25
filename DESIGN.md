# an_modules 架构与设计文档

本文档记录 `an_modules` 当前版本的完整架构设计、核心状态机、并发与生命周期边界、路由与资源隔离机制，以及关键设计取舍。

---

## 1. 设计目标与核心原则

`an_modules` 面向 Flutter 业务模块化场景，提供模块注册、依赖解析、异步初始化、嵌套容器路由隔离与模块资源隔离能力。当前设计遵循以下核心原则：

1. **注册与执行解耦**：`ModuleContainer` 只负责 append-only 的模块注册、依赖拓扑排序与路由元信息聚合；初始化执行状态全部独立存放在 `_ModuleContainerInitRunner` 中，不污染容器对象。
2. **容器不可变只增（Append-only）**：`_registry` 和容器内部 `_modules` 不提供公开的反注册/移除/重置 API，确保全局容器标识与已解析依赖关系稳定一致。
3. **单容器多挂载隔离**：普通子容器每次被 `ModuleContainerInitializer` 挂载都会创建独立的 `_ModuleContainerInitRunner`，同一子容器可同时挂载在多个嵌套 `Navigator` 页面中，彼此加载、重试与错误互不影响。
4. **`core` 全局单次、`app` 按活跃周期单例**：
   - `core` 通过 `_coreInitSession`（`persistent: true`）保证在整个进程生命周期内仅初始化一次，即便是在没有 `AppInitializer` 的普通 Flutter App 中多次进出子容器页面也不重复执行。
   - `app` 通过 `_appInitSession`（`persistent: false`）在活跃挂载期间共享同一个 runner；所有挂载全部卸载后释放 runner，下次挂载创建新会话。
5. **失败显式暴露且不留脏状态**：`_initialize()` 采用事务化提交与失败回滚；跨容器依赖缺失非 `core` 父容器时直接抛 `StateError`；`routeParser` 循环转换与无可用上下文均显式报错。

---

## 2. 模块与文件结构

`lib/an_modules.dart` 仅导出 `lib/src/modules.dart`，其余实现通过 `part` 组织在同一 library 内，方便共享私有符号与严格控制公开 API 面。

```mermaid
flowchart TD
    Entry["lib/an_modules.dart"] --> Modules["modules.dart (公开API/typedef/Module/ModuleContainer)"]
    Modules --> Container["container.dart (_app/_ModuleContainer/注册表入口)"]
    Modules --> Core["container_core.dart (kCoreContainerId/_CoreModuleContainer)"]
    Modules --> Base["container_base.dart (_ModuleContainerBase)"]
    Modules --> Sorted["container_sorted.dart (_registry/依赖校验/拓扑排序)"]
    Modules --> Init["container_initializer.dart (事务化_initialize/路由聚合)"]
    Modules --> Routes["container_routes.dart (_ContainerContextRegistry/路由工厂)"]
    Modules --> Runner["container_module_initializer.dart (MIContext/InitRunner/SingletonSession/_MInitializer)"]
    Modules --> Modular["modular.dart (_Module/legacy初始化器包装)"]
    Modules --> Widgets["widgets.dart (AppInitializer/ModuleContainerInitializer/Scope/AssetBundle)"]
    Modules --> LegacyRoutes["routes.dart (已废弃 ModulePackage 别名)"]
    Modules --> Mat["material_support.dart (defaultPageRouteGenerator)"]
```

---

## 3. 容器体系与层级模型

| 容器类型 | 标识 | 实例生命周期 | `parentContainerId` 约束 | 初始化会话策略 |
| --- | --- | --- | --- | --- |
| `_CoreModuleContainer` | `kCoreContainerId = "core"` | 全局单例 `_core` | 禁止设置（`_parentContainer` 恒为 `null`）；debug 下禁止声明 `pages`/`routes`/`initializer`/`routeParser` | `_coreInitSession`（`persistent: true`） |
| `_AppModuleContainer` | `kAppContainerId = "app"` | 全局单例 `_app` | 禁止修改（默认指向 `core`） | `_appInitSession`（`persistent: false`） |
| 普通 `_ModuleContainer` | 自定义非空 `id` | `_registry` 中唯一 | 仅允许在 `_isInitialized == false` 时设置一次；默认指向 `core` | 每次挂载创建独立 `_ModuleContainerInitRunner` |

### `parentContainerId` 校验规则（`container_sorted.dart`）
1. 容器已完成初始化（`_isInitialized == true`）时禁止修改 -> 抛 `StateError`。
2. `containerId` 为空 -> 抛 `ArgumentError`。
3. `containerId == id`（自引用）-> 抛 `StateError`。
4. 重复设置（`parentId != kCoreContainerId`）-> 抛 `StateError`（debug/release 行为一致）。
5. 沿 `_registry` 向上追踪检测到跨容器父子环（如 `A -> B -> C -> A`）-> 抛 `StateError`。
6. 允许“先设置 `parentContainerId`、后注册父容器模块”的声明顺序；若最终初始化时发现 `requiredDependencies` 无法解析且非 `core` 父容器仍未注册，在 `_topologicalSort()` 中抛包含父容器 id 的明确 `StateError`。

---

## 4. 依赖解析与事务化初始化

### 4.1 依赖解析与拓扑排序（`container_sorted.dart`）
- **同容器环检测**：DFS 仅针对当前容器内部声明的依赖（`requiredDependencies` 与 `optionalDependencies` 中存在于 `_modules` 的项），检测到环即抛 `StateError` 并输出环路径。
- **跨容器依赖解析**：
  - `requiredDependencies`：当前容器不存在时沿 `_parentContainer` 递归查找；若整条父链均不存在则抛 `StateError`（若非 `core` 父容器未注册则附带提示）。
  - `optionalDependencies`：仅在当前容器内建边参与排序；运行时仍会识别是否属于父容器模块。
- **Kahn 拓扑排序**：使用 `List<String>` + 索引游标 `head` 实现 $O(n)$ 出队，避免 `removeAt(0)` 的 $O(n^2)$ 开销。

### 4.2 事务化 `_initialize()` 与冲突检测（`container_initializer.dart`）
- `ModuleContainerInitializer` 构造阶段**不再**触发 `_initialize()`，而是延后到 `State.initState()`（及 `didUpdateWidget()` 容器变更时）。
- `_initialize()` 执行流程：
  1. 若 `_isInitialized` 已为 `true` 直接返回。
  2. 先执行 `sortModules()` 与 `_onInitialized(modules)`（此时未修改任何内部集合）。
  3. 对 `_sortedModulesCache`、`_allModuleInitializers`、`_allModuleRouteParsers`、`_allModuleRoutes`、`_allModulePages`、`_allModuleNames` 记录快照。
  4. 依次调用 `module._initialize(this)`：
     - debug `assert` 下检查同容器内跨模块重复 `routes` 或 `pages`，冲突直接抛 `StateError`。
     - 包装每个 `page`：先应用 `pageWrapper`，再对非内置模块（`name.isNotEmpty && !isIntraModule`）包裹 `_ModuleAssetBundleManager`。
  5. 若过程中任一步抛异常，在 `catch` 中完整回滚所有快照并保持 `_isInitialized = false`，避免容器陷入“永久半初始化且锁死注册”。
  6. 全部成功后最后置 `_isInitialized = true`。

---

## 5. 运行时初始化执行模型

### 5.1 任务状态机（`container_module_initializer.dart`）

```mermaid
stateDiagram-v2
    [*] --> idle
    idle --> success: 无 executor（迭代直接完成）
    idle --> running: 依赖满足，调用 _run()
    running --> success: executor 正常返回
    running --> idle: _NoActiveContextException 且 _activeContext == null
    running --> waitingUser: 抛异常且配置了 initializerErrorBuilder
    running --> success: 抛异常且未配置 initializerErrorBuilder（忽略）
    waitingUser --> idle: controller.retry()（count+1，清空 lastError/lastStackTrace）
    waitingUser --> success: controller.ignore()
```

### 5.2 关键机制
- **迭代式 `_schedule()`**：无 `executor` 的任务通过 `while (progressed)` 迭代推进，避免深依赖链触发 Dart 栈溢出，并合并同步成功通知。
- **`MIContext` 与堆栈记录**：
  - `MIContext` 保存 `count`、`lastError`、`lastStackTrace`。
  - `copyWith` 使用 `_kUnset` 哨兵区分“未传入”与“显式传 `null`”，确保 `retry()` 能真正清空 `lastError` 与 `lastStackTrace`。
  - `attempt.context` 通过 `_contextProvider` 动态读取当前存活挂载点的 `BuildContext`；执行结束进入 `finally` 后立即置空防止持有过期上下文；若无存活挂载点则抛出 `_NoActiveContextException`。
- **无可用上下文退回 `idle`**：当 `core`（`persistent: true`）在异步执行期间所有挂载均被卸载，后续恢复执行读取 `attempt.context` 抛出 `_NoActiveContextException` 且 `_activeContext == null` 时，`_run()` 将任务重置回 `MIState.idle`（既不静默标为 `success`，也不污染 `waitingUser`），等待下次重新挂载继续执行。
- **`onceInitializer` 重试语义（`modular.dart`）**：`_onceNeedCall = false` 置于 `onceInitializer!(attempt.context)` 成功返回之后，避免首次执行抛异常后重试被跳过。

### 5.3 跨容器父依赖与 `core` 特殊性
- `_ownerContainerIdInParents(dep)` 沿 `_parentContainer` 迭代查找声明了 `dep` 的最近祖先容器 id。
- **非 `core` 父容器**：
  - `_MInitializerState._collectAncestorScopes` 通过 `context.visitAncestorElements` 收集祖先 `_ModuleContainerScope` 中已就绪的 `runner` 以及处于 `core` 前置等待中的 `pendingIds`，并对祖先 `InheritedElement` 调用 `context.dependOnInheritedElement(element)` 建立真实依赖（避免被子容器自身的 `_ModuleContainerScope` 遮蔽）。
  - `requiredDependencies`：父容器已挂载时订阅其 `runner.changes` 等待对应任务 `success`；父容器处于 `pendingIds`（正在等待 `core` 完成）时保持等待；父容器根本不在祖先树中时，在 `didChangeDependencies()` 中由 `validateParentDependencies()` 同步抛 `StateError`，不启动任何初始化。
  - `optionalDependencies`：父容器已挂载或 pending 时等待其完成；父容器未挂载时直接跳过放行。
- **`core` 容器**：
  - `core` 不通过 `_ModuleContainerScope` 暴露（保证 `findModuleContainer()` 语义清晰），`_isParentDepSatisfied` 直接查询 `_coreInitSession._runner?.isTaskSuccess(dep)`。
  - 通过 `ModuleContainerInitializer` 挂载时，内层容器一定在 `_core` 的 `onSuccess` 之后构建；若脱离 `ModuleContainerInitializer` 直接运行且 `core` 对应任务未完成，`requiredDependencies` 抛 `StateError`（防止永久挂起），`optionalDependencies` 直接放行。

---

## 6. Widget 树结构、Scope 查找与 Loading 保活

```mermaid
sequenceDiagram
    participant Widget as ModuleContainerInitializer
    participant CoreInit as _MInitializer(_core, exposeRunnerScope: false)
    participant SubInit as _MInitializer(container, exposeRunnerScope: true)
    participant Legacy as _ModuleContainerInitializer
    participant Child as widget.child

    Widget->>Widget: initState() 调用 container._initialize()
    Widget->>CoreInit: 渲染 keyedLoading（实例私有 _loadingKey）
    CoreInit->>CoreInit: _coreInitSession.runAll()（全局仅执行一次）
    CoreInit-->>SubInit: _core 完成后切换 onSuccess，keyedLoading 重挂保留 State
    SubInit->>SubInit: 收集并订阅祖先 Scope / 校验父依赖 / runAll()
    SubInit-->>Legacy: container 完成后通过 _ModuleContainerScope(runner) 暴露上下文
    Legacy->>Child: 逆序包裹旧版 module.initializer（使用无 key 的 rawLoading）
```

- **实例私有 `_loadingKey`**：每个 `_ModuleContainerInitializerWidgetState` 持有独立的 `GlobalKey`，包裹在 `KeyedSubtree(key: _loadingKey, child: rawLoading)` 中供外层 `_core` 与内层 `container` 复用，使 `_core -> container` 过渡不重置 `loading` 动画/状态，且并发挂载互不冲突。
- **旧版 `module.initializer` 传 `rawLoading`**：多个旧版 `initializer` wrapper 可能同时渲染 `loading`，不传 `_loadingKey` 以避免 `GlobalKey` 重复挂载崩溃。
- **`BuildContextModuleContainerExt`**：
  - `findModuleContainer([String? containerId])`：无参时通过 `getInheritedWidgetOfExactType<_ModuleContainerScope>()` 返回最近容器；有参时通过 `visitAncestorElements` 由近到远按 `id` 查找（空串或未找到返回 `null`）。
  - `getModuleContainer([String? containerId])`：未找到时抛 `StateError`。
- **构造参数校验**：`ModuleContainerInitializer` 的 `_container()` 显式检查 `moduleContainer` 与 `modulePackage` 不可同时为空，在 debug/release 下统一抛 `ArgumentError`。

---

## 7. 路由系统与资源隔离

### 7.1 路由生成与 `BuildContext` 绑定（`container_routes.dart`）
- **`_ContainerContextRegistry`**：按容器维护活跃挂载点的 `_ContainerContextHandle` 列表（LIFO 优先取最新且 `mounted` 的 context），供兼容 API `generateRouteFactory` 使用。
- **`generateRouteFactory`**：缓存 `_cachedRouteFactory` 闭包避免重复分配；运行时动态读取 `_defaultPageRouteGenerator`，因此设置 `pageRouteGenerator` 仍即时生效。
- **`generateRouteFactoryOf(GlobalKey<NavigatorState> navigatorKey)`**：为嵌套 `Navigator` 创建绑定到指定 `navigatorKey` 的路由工厂，每次路由解析动态读取 `navigatorKey.currentContext`，确保 `routeParser` 收到当前 `Navigator` 挂载点对应的 `BuildContext`；若未挂载或 `!context.mounted` 则抛 `StateError`。
- **`routeParser` 环检测**：使用 `({String? name, Object? arguments, Type type})` 集合记录已解析路径，检测循环转换并抛 `StateError`；若无活跃 `context` 则抛 `StateError`。
- **页面与自定义路由**：优先查找 `_allModuleRoutes`（`MPageRouteBuilder`），存在则与 `_allModulePages` 内容组合；否则查找 `_allModulePages` 并使用 `_defaultPageRouteGenerator` 构建默认路由。

### 7.2 模块资源隔离（`widgets.dart`）
- `_ModuleAssetBundleManager` 为非内置模块（`name.isNotEmpty && !isIntraModule`）注入 `_ModuleAssetBundle`。
- `_ModuleAssetBundle` 继承 `CachingAssetBundle`：
  - 仅对 `key.startsWith('assets/')` 的资源尝试优先加载 `packages/$_package/$key`，失败回退到 `_parent.load(key)`。
  - 利用 `CachingAssetBundle` 内建缓存支持 `loadString` / `loadStructuredData`，并在 `dispose()` 时调用 `clear()` 释放缓存。

---

## 8. 关键约束与取舍

1. **不提供容器反注册/重置 API**：保持 append-only 设计，避免运行时销毁共享容器导致路由和依赖图不一致。
2. **测试隔离建议**：同一 Dart test 文件共享同一 isolate 中的全局 `_core` 和 `_app` 单例，涉及 `_core` 异步状态机的测试需拆分独立测试文件（如 `core_context_retry_test.dart`、`loading_state_preserve_test.dart`、`async_core_parent_loading_test.dart`、`core_parent_dep_test.dart`）。
3. **旧版 `module.initializer` 过渡**：因已废弃且支持多 wrapper 并发显示 `loading`，不复用 `_loadingKey`，过渡时 `loading` 会重建一次。

---

## 9. 测试覆盖矩阵

| 测试文件 | 主要覆盖场景 |
| --- | --- |
| `test/module_test.dart` | `Module` 默认属性与自定义属性（含 `isIntraModule`、`optionalDependencies`） |
| `test/container_test.dart` | 容器注册、自定义 `containerId`、重复模块抛 `StateError` |
| `test/dependency_sort_test.dart` | 必选/可选依赖拓扑排序、缺失依赖与循环依赖检测 |
| `test/routes_test.dart` | `generateRouters` 页面生成、`pageWrapper` 包装 |
| `test/other_configs_test.dart` | `otherConfigs` 提取与转换扩展方法 |
| `test/context_lookup_test.dart` | `findModuleContainer` / `getModuleContainer` 就近查找、按名向上查找、loading 阶段查找、未找到返回 `null` 或抛 `StateError` |
| `test/singleton_containers_test.dart` | `core` / `app` 严格单例、`core` 全局单次执行、`app` 按活跃周期重建 |
| `test/container_lifecycle_test.dart` | 重挂载重执行、过期异步结果隔离、并发独立 runner、错误隔离、`MIContext.copyWith` 清空 `lastError`、`parentContainerId` 校验与环检测、`routeParser` 环与无上下文检测、`onceInitializer` 重试语义、200 模块迭代防栈溢出 |
| `test/nested_navigation_test.dart` | 完整 App 多页面嵌套 `Navigator`、共享子容器同时多页挂载与错误隔离 |
| `test/plain_app_nested_container_test.dart` | 无 `AppInitializer` 的普通 App 多次进出子容器页面：`core` 仅执行一次，子容器每次进入重新初始化 |
| `test/group_b_features_test.dart` | 跨容器父依赖等待、非 `core` 父容器未挂载报错、`optionalDependencies` 未挂载跳过、`generateRouteFactoryOf(navigatorKey)` 绑定与未挂载/卸载保护、`initState` 延后初始化、`lastStackTrace` 记录与清空、`generateRouteFactory` 缓存、`_initialize` 失败回滚、重复 `page`/`route` 冲突检测、重复设置 `parentContainerId`、未注册父容器提示、缺少容器参数抛 `ArgumentError` |
| `test/loading_state_preserve_test.dart` | `_core -> container` 过渡期间 `StatefulWidget` loading `State` 保活与并发无 `GlobalKey` 冲突 |
| `test/core_context_retry_test.dart` | `core` 执行期间全部卸载导致 `attempt.context` 无可用上下文时退回 `idle`，下次挂载使用新上下文继续执行成功 |
| `test/core_parent_dep_test.dart` | 子容器依赖 `core` 模块时不依赖 `_ModuleContainerScope` 暴露即可按序完成 |
| `test/async_core_parent_loading_test.dart` | 异步 `core` 未完成时，`parent.loading` 内嵌依赖 `parent` 的子容器先等 `core` 再等 `parent` 依赖 |
