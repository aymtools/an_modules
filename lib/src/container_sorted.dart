part of 'modules.dart';

/// 全局容器注册表（append-only，不提供移除/注销接口）。
final Map<String, _ModuleContainer> _registry = {};

/// 负责模块注册、父容器关系校验、环检测与拓扑排序的 mixin。
mixin _ModuleContainerSorted on _ModuleContainerBase {
  /// 父容器 id；普通容器与 `app` 默认以 `kCoreContainerId` 为父容器。
  String parentId = kCoreContainerId;

  /// 当前容器已注册的模块映射（key 为模块名）。
  final Map<String, Module> _modules = {};

  // -------------------------
  // 模块注册与父容器设置
  // -------------------------

  @override
  void register(Module module) {
    if (_isInitialized) {
      throw StateError('ModuleContainer already initialized: $id');
    }
    if (_modules.containsKey(module.name)) {
      throw StateError('Module already registered: ${module.name}');
    }
    assert(() {
      if (module.name.isEmpty) {
        // 仅允许 app 根容器注册匿名模块（例如仅承载主工程根路由）。
        if (id == kAppContainerId) {
          return true;
        } else {
          throw StateError('Module name is empty');
        }
      }
      return true;
    }(), '${module.name} is empty');

    _modules[module.name] = module;
  }

  /// 设置当前容器的父容器 id。
  ///
  /// 约束：
  /// - 初始化后不可修改；
  /// - 不可为空、不可自引用、不可重复设置；
  /// - 不可构成跨容器父子环（如 `A -> B -> C -> A`）；
  /// - 允许先设置 `parentContainerId` 再注册父容器模块；若初始化时父容器仍未注册且存在缺失的必选依赖，
  ///   将在 [_topologicalSort] 中给出包含父容器 id 的明确错误。
  @override
  set parentContainerId(String containerId) {
    if (_isInitialized) {
      throw StateError('ModuleContainer already initialized: $id');
    }
    if (containerId.isEmpty) {
      throw ArgumentError.value(
        containerId,
        'containerId',
        'Parent containerId cannot be empty',
      );
    }
    if (containerId == id) {
      throw StateError('ModuleContainer cannot be its own parent: $id');
    }
    if (parentId != kCoreContainerId) {
      throw StateError('parentContainerId cannot be set multiple times: $id');
    }

    // 沿父容器链检测跨容器循环引用（如 A -> B -> A 或 A -> B -> C -> A）。
    String? currentId = containerId;
    final visited = <String>{id};
    while (currentId != null && currentId != kCoreContainerId) {
      if (!visited.add(currentId)) {
        throw StateError(
          'Circular container parent detected: $id -> $containerId',
        );
      }
      final parent = currentId == kAppContainerId ? _app : _registry[currentId];
      if (parent == null) break;
      currentId = parent.parentId;
    }

    parentId = containerId;
  }

  /// 对当前容器内的模块执行环检测与 Kahn 拓扑排序。
  @override
  List<Module> sortModules() {
    final cycle = _detectCycleInCurrentContainer();
    if (cycle != null) {
      throw StateError(
        'Circular dependency detected:\n'
        '${cycle.join(' -> ')}',
      );
    }
    return _topologicalSort();
  }

  // -------------------------
  // 容器层级辅助方法
  // -------------------------

  /// 解析当前父容器实例；若非 `core` 父容器尚未注册则返回 `null`。
  _ModuleContainer? get _parentContainer {
    if (parentId == kAppContainerId) {
      return _app;
    }
    if (parentId == kCoreContainerId) {
      return _core;
    }

    return _registry[parentId];
  }

  /// 判断模块是否声明在当前容器内。
  bool _existsInCurrentContainer(String moduleName) {
    return _modules.containsKey(moduleName);
  }

  /// 判断模块是否存在于当前容器或其任意祖先容器链中。
  bool _existsInHierarchy(String moduleName) {
    if (_modules.containsKey(moduleName)) return true;
    return _parentContainer?._existsInHierarchy(moduleName) ?? false;
  }

  /// 判断指定依赖是否声明在父容器链中。
  bool _depForParent(String dep) {
    return _ownerContainerIdInParents(dep) != null;
  }

  /// 沿父容器链向上查找声明了 [dep] 的最近祖先容器 id；未找到返回 `null`。
  String? _ownerContainerIdInParents(String dep) {
    var parent = _parentContainer;
    while (parent != null) {
      if (parent.hasModule(dep)) return parent.id;
      parent = parent._parentContainer;
    }
    return null;
  }

  // -------------------------
  // 环检测（DFS，仅检查当前容器内部依赖）
  // -------------------------

  /// 使用深度优先搜索检测当前容器内的循环依赖，若存在则返回完整环路径。
  List<String>? _detectCycleInCurrentContainer() {
    final visited = <String>{};
    final visiting = <String>{};
    final path = <String>[];

    List<String>? dfs(String name) {
      if (visiting.contains(name)) {
        final index = path.indexOf(name);
        return [...path.sublist(index), name];
      }

      if (visited.contains(name)) return null;

      visiting.add(name);
      path.add(name);

      final module = _modules[name]!;

      final deps = [
        ...module.requiredDependencies.where(_existsInCurrentContainer),
        ...module.optionalDependencies.where(_existsInCurrentContainer),
      ];

      for (final dep in deps) {
        final result = dfs(dep);
        if (result != null) return result;
      }

      visiting.remove(name);
      path.removeLast();
      visited.add(name);
      return null;
    }

    for (final name in _modules.keys) {
      final result = dfs(name);
      if (result != null) return result;
    }

    return null;
  }

  // -------------------------
  // 拓扑排序（Kahn 算法，O(V + E)）
  // -------------------------

  /// 基于入度表与索引游标队列对当前容器模块进行拓扑排序。
  List<Module> _topologicalSort() {
    final inDegree = <String, int>{};
    final graph = <String, List<String>>{};

    for (final name in _modules.keys) {
      inDegree[name] = 0;
      graph[name] = [];
    }

    for (final module in _modules.values) {
      // ===== 必选依赖 =====
      for (final dep in module.requiredDependencies) {
        // 依赖位于当前容器内：建立依赖边。
        if (_existsInCurrentContainer(dep)) {
          graph[dep]!.add(module.name);
          inDegree[module.name] = inDegree[module.name]! + 1;
          continue;
        }

        // 依赖位于父容器链（含 app / core）：允许跨容器引用，运行时再等待对应容器完成。
        if (_parentContainer != null &&
            _parentContainer!._existsInHierarchy(dep)) {
          continue;
        }

        if (id != kCoreContainerId &&
            parentId != kCoreContainerId &&
            _parentContainer == null) {
          throw StateError(
            'Missing required dependency: '
            '${module.name} depends on $dep '
            '(parent container "$parentId" is not registered)',
          );
        }

        throw StateError(
          'Missing required dependency: '
          '${module.name} depends on $dep',
        );
      }

      // ===== 可选依赖 =====
      for (final dep in module.optionalDependencies) {
        // 可选依赖仅在存在于当前容器内时参与容器内拓扑建边。
        if (_existsInCurrentContainer(dep)) {
          graph[dep]!.add(module.name);
          inDegree[module.name] = inDegree[module.name]! + 1;
        }
      }
    }

    final queue = <String>[
      for (final e in inDegree.entries)
        if (e.value == 0) e.key
    ];

    final result = <Module>[];

    // 使用游标下标出队，避免 List.removeAt(0) 带来的 O(n^2) 搬移开销。
    var head = 0;
    while (head < queue.length) {
      final name = queue[head++];
      result.add(_modules[name]!);

      for (final next in graph[name]!) {
        inDegree[next] = inDegree[next]! - 1;
        if (inDegree[next] == 0) {
          queue.add(next);
        }
      }
    }

    return result;
  }

  /// 判断当前容器是否已注册指定名称的模块。
  @override
  bool hasModule(String moduleName) {
    return _modules.containsKey(moduleName);
  }

  /// 获取指定模块的 `otherConfigs`；容器未初始化时返回空映射。
  @override
  Map<String, Object?> getModuleOtherConfigs(String moduleName) {
    if (!_isInitialized) return {};
    final m = _modules[moduleName];
    if (m == null || m is! _Module) return {};
    return m.otherConfigs;
  }
}
