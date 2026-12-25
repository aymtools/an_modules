part of 'modules.dart';

/// 全局唯一的 `app` 根容器实例。
final _ModuleContainer _app = _AppModuleContainer._();

/// `app` 根容器实现。
///
/// 默认父容器为 `core`，且不允许外部修改父子关系；
/// 其运行时会话 `_appInitSession` 采用 `persistent: false`，按活跃挂载周期创建与释放。
class _AppModuleContainer extends _ModuleContainer {
  _AppModuleContainer._() : super._(id: kAppContainerId);

  /// `app` 根容器固定直属 `core`，禁止更改父容器。
  @override
  set parentContainerId(String containerId) {
    throw StateError('AppModuleContainer parent cannot be changed');
  }
}

// =========================
// ModuleContainer 定义
// =========================

/// 模块容器内部具体实现。
///
/// 采用 append-only 策略在全局 `_registry` 中注册，不提供反注册或移除能力；
/// 仅保存模块注册表、依赖图与路由元数据，与每次挂载的初始化执行器解耦。
class _ModuleContainer extends ModuleContainer
    with
        _ModuleContainerBase,
        _ModuleContainerRoutes,
        _ModuleContainerSorted,
        _ModuleContainerInitializers {
  /// 当前容器唯一标识。
  @override
  final String id;

  _ModuleContainer._({
    required this.id,
  }) : super._() {
    if (_registry.containsKey(id)) {
      throw StateError('ModuleContainer already exists: $id');
    }
    _registry[id] = this;
  }

  /// 获取已有容器；若不存在则创建并写入 `_registry`。
  ///
  /// 对 `app` 与 `core` 始终返回对应的全局单例实例。
  static _ModuleContainer _getOrCreate(String id) {
    if (id.isEmpty) return throw StateError('ModuleContainer id is empty');
    if (id == kAppContainerId) return _app;
    if (id == kCoreContainerId) return _core;
    return _registry.putIfAbsent(id, () => _ModuleContainer._(id: id));
  }

  /// 按 [id] 查找已注册容器，不存在或 [id] 为空时返回 `null`。
  static _ModuleContainer? _getOrNull(String id) {
    if (id.isEmpty) return null;
    if (id == kAppContainerId) return _app;
    if (id == kCoreContainerId) return _core;
    return _registry[id];
  }

  /// 判断指定 [id] 的容器是否已存在（`app` 与 `core` 恒为 `true`）。
  static bool _hasContainer(String id) {
    if (id.isEmpty) return false;
    if (id == kAppContainerId) return true;
    if (id == kCoreContainerId) return true;
    return _registry.containsKey(id);
  }
}
