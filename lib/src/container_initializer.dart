part of 'modules.dart';

/// 负责容器初始化流程、拓扑排序缓存与模块元信息聚合的 mixin。
mixin _ModuleContainerInitializers on _ModuleContainerBase {
  /// 已注册模块中提供的旧版自定义 Widget 包装初始化器列表（按拓扑排序顺序）。
  final List<MInitializer> _allModuleInitializers = [];

  /// 初始化完成后按拓扑顺序记录的模块名称列表。
  final List<String> _allModuleNames = [];

  /// 拓扑排序后的不可变模块列表缓存，供每次挂载创建 `_ModuleContainerInitRunner` 使用。
  List<Module> _sortedModulesCache = const [];

  @override
  bool _isInitialized = false;

  /// 获取拓扑排序后的模块缓存列表。
  List<Module> get _sortedModules => _sortedModulesCache;

  /// 事务化执行容器元信息初始化（幂等）。
  ///
  /// 1. 先执行 [sortModules] 与 [_onInitialized]，在未修改内部集合前完成环检测与容器约束校验；
  /// 2. 对各聚合集合记录快照，依次收集模块路由、页面、解析器与初始化器；
  /// 3. 若任一步抛异常（包括重复路由/页面冲突），完整回滚快照并保持 `_isInitialized == false`，
  ///    防止容器陷入“永久半初始化且无法补注册”的脏状态；
  /// 4. 全部成功后最后将 `_isInitialized` 置为 `true`。
  @override
  void _initialize() {
    super._initialize();
    if (_isInitialized) return;

    final modules = sortModules();
    _onInitialized(modules);

    final prevSorted = _sortedModulesCache;
    final prevInitCount = _allModuleInitializers.length;
    final prevParserCount = _allModuleRouteParsers.length;
    final prevRoutes = Map<String, MPageRouteBuilder>.of(_allModuleRoutes);
    final prevPages = Map<String, MPageBuilder>.of(_allModulePages);
    final prevNamesCount = _allModuleNames.length;

    try {
      for (final module in modules) {
        module._initialize(this);
      }
      _sortedModulesCache = List.unmodifiable(modules);
      _allModuleNames.addAll(modules.map((e) => e.name));
      _isInitialized = true;
    } catch (_) {
      _sortedModulesCache = prevSorted;
      _allModuleInitializers.removeRange(
          prevInitCount, _allModuleInitializers.length);
      _allModuleRouteParsers.removeRange(
          prevParserCount, _allModuleRouteParsers.length);
      _allModuleRoutes
        ..clear()
        ..addAll(prevRoutes);
      _allModulePages
        ..clear()
        ..addAll(prevPages);
      _allModuleNames.removeRange(prevNamesCount, _allModuleNames.length);
      rethrow;
    }
  }

  /// 返回初始化完成后的模块名只读拷贝。
  @override
  List<String> getModulesNames() => List.from(_allModuleNames, growable: false);
}

extension on Module {
  /// 将单个模块的旧版初始化器、路由解析器、自定义路由与页面包装注册到目标容器中。
  void _initialize(_ModuleContainerInitializers container) {
    if (initializer != null) {
      container._allModuleInitializers.add(initializer!);
    }

    if (routeParser != null) {
      container._allModuleRouteParsers.add(routeParser!);
    }

    // 在 debug 模式下拦截同容器内跨模块的同名 route 或 page 冲突，避免静默覆盖。
    // 注：同一模块内部允许在 routes 与 pages 中使用相同 key（自定义 PageRoute + 页面内容）。
    assert(() {
      for (final routeName in routes.keys) {
        if (container._allModuleRoutes.containsKey(routeName)) {
          throw StateError(
            'Duplicate route "$routeName" in container "${container.id}" '
            '(module "$name")',
          );
        }
      }
      for (final pageName in pages.keys) {
        if (container._allModulePages.containsKey(pageName)) {
          throw StateError(
            'Duplicate page "$pageName" in container "${container.id}" '
            '(module "$name")',
          );
        }
      }
      return true;
    }());

    container._allModuleRoutes.addAll(routes);

    final wrapper = pageWrapper;
    final modulePages = <String, Widget Function(Object? arguments)>{
      for (var page in pages.entries)
        page.key: (arg) {
          Widget pageContent = page.value.call(arg);
          if (wrapper != null) {
            pageContent = wrapper(pageContent);
          }
          // 对非内置模块（存在包名且非 intraModule）注入独立的 AssetBundle 实现资源隔离。
          if (name.isNotEmpty && !isIntraModule) {
            pageContent = _ModuleAssetBundleManager(
              packageName: name,
              child: pageContent,
            );
          }
          return pageContent;
        },
    };
    container._allModulePages.addAll(modulePages);
  }
}
