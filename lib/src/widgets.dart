part of 'modules.dart';

/// 为非内置模块页面注入并管理隔离的 [_ModuleAssetBundle]。
class _ModuleAssetBundleManager extends StatefulWidget {
  final String packageName;
  final Widget child;

  const _ModuleAssetBundleManager(
      {required this.packageName, required this.child});

  @override
  State<_ModuleAssetBundleManager> createState() =>
      _ModuleAssetBundleManagerState();
}

class _ModuleAssetBundleManagerState extends State<_ModuleAssetBundleManager> {
  _ModuleAssetBundle? _assetBundle;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(covariant _ModuleAssetBundleManager oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.packageName != oldWidget.packageName) {
      _assetBundle = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    _assetBundle ??=
        _ModuleAssetBundle(DefaultAssetBundle.of(context), widget.packageName);
    return DefaultAssetBundle(
      bundle: _assetBundle!,
      child: widget.child,
    );
  }

  @override
  void dispose() {
    super.dispose();
    _assetBundle?.clear();
  }
}

/// 具备缓存能力的模块级资源包。
///
/// 仅对以 `assets/` 开头的资源 key 尝试优先加载 `packages/$_package/$key`，
/// 找不到时自动回退至父级 [_parent]；继承 [CachingAssetBundle] 以复用字符串/结构化数据缓存。
class _ModuleAssetBundle extends CachingAssetBundle {
  final String _package;
  final AssetBundle _parent;

  _ModuleAssetBundle(this._parent, this._package);

  @override
  Future<ByteData> load(String key) {
    if (key.startsWith('assets/')) {
      return _parent
          .load('packages/$_package/$key')
          .catchError((_) => _parent.load(key));
    }
    return _parent.load(key);
  }
}

/// App 根容器（`Module.app`）的初始化管理器，用于自动化执行模块初始化流程。
class AppInitializer extends ModuleContainerInitializer {
  /// [loading] 执行异步初始化期间展示的占位 UI。
  AppInitializer({super.key, required super.loading, required super.child})
      : super(moduleContainer: _app);

  /// 供 `MaterialApp.builder` 直接使用的快捷构造方法。
  /// ignore: non_constant_identifier_names
  static Widget Function(BuildContext, Widget?) builder(
          {required Widget initializing, TransitionBuilder? builder}) =>
      (context, child) => AppInitializer(
            loading: initializing,
            child: builder == null
                ? child!
                : Builder(
                    builder: (context) => builder(context, child),
                  ),
          );
}

/// 解析容器参数（兼容已废弃的 `modulePackage`），两者皆空时显式抛出 [ArgumentError]。
_ModuleContainer _container(
  ModuleContainer? modulePackage,
  ModuleContainer? moduleContainer,
) {
  if (modulePackage != null && modulePackage is _ModuleContainer) {
    return modulePackage;
  }
  if (moduleContainer == null) {
    throw ArgumentError(
      'Either moduleContainer or modulePackage must be provided',
    );
  }
  return moduleContainer as _ModuleContainer;
}

/// 旧版初始化管理器别名，仅用于向后兼容。
@Deprecated('use ModuleContainerInitializer')
typedef ModulesInitializer = ModuleContainerInitializer;

/// 模块容器初始化管理器。
///
/// 会先确保全局 `core` 容器初始化完成（全局仅一次），再为当前挂载创建独立的容器初始化执行器；
/// 容器元数据初始化（`_initialize()`）延后至 `State.initState()` 执行。
class ModuleContainerInitializer extends StatefulWidget {
  final ModuleContainer moduleContainer;
  final Widget loading;
  final Widget child;

  /// [moduleContainer] 指定目标模块容器；[loading] 为初始化期间展示的 UI。
  ModuleContainerInitializer(
      {super.key,
      @Deprecated('use moduleContainer') ModuleContainer? modulePackage,
      ModuleContainer? moduleContainer,
      required this.loading,
      required this.child})
      : moduleContainer = _container(modulePackage, moduleContainer);

  /// 供 `builder` 参数使用的快捷构造方法。
  /// ignore: non_constant_identifier_names
  static Widget Function(BuildContext, Widget?) builder(
          {@Deprecated('use moduleContainer') ModuleContainer? modulePackage,
          ModuleContainer? moduleContainer,
          required Widget initializing,
          TransitionBuilder? builder}) =>
      (context, child) => ModuleContainerInitializer(
            moduleContainer: _container(modulePackage, moduleContainer),
            loading: initializing,
            child: builder == null
                ? child!
                : Builder(
                    builder: (context) => builder(context, child),
                  ),
          );

  /// 供 `AppBuilder` 使用的快捷构造方法，等价于 [AppInitializer.builder]。
  /// ignore: non_constant_identifier_names
  static Widget Function(BuildContext, Widget?) builderApp(
          {required Widget initializing, TransitionBuilder? builder}) =>
      AppInitializer.builder(initializing: initializing, builder: builder);

  @override
  State<ModuleContainerInitializer> createState() =>
      _ModuleContainerInitializerWidgetState();
}

class _ModuleContainerInitializerWidgetState
    extends State<ModuleContainerInitializer> {
  /// 每个挂载实例私有的 `GlobalKey`，用于在 `_core -> container` 阶段过渡时复用 `loading` 的 `State`，
  /// 避免动画/状态被重置，同时保证并发挂载彼此不冲突。
  final GlobalKey _loadingKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    (widget.moduleContainer as _ModuleContainer)._initialize();
  }

  @override
  void didUpdateWidget(covariant ModuleContainerInitializer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moduleContainer != widget.moduleContainer) {
      (widget.moduleContainer as _ModuleContainer)._initialize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final container = (widget.moduleContainer as _ModuleContainer);
    final rawLoading = widget.loading;
    final keyedLoading = KeyedSubtree(
      key: _loadingKey,
      child: rawLoading,
    );
    final Widget initializer;
    if (identical(container, _core)) {
      initializer = _MInitializer(
        moduleContainer: _core,
        loading: (_) => keyedLoading,
        onSuccess: (_) => _ModuleContainerInitializer(
          moduleContainer: container,
          loading: rawLoading,
          child: widget.child,
        ),
      );
    } else {
      // 外层前置 core 阶段不暴露 runner scope，避免 findModuleContainer() 误返回 core；
      // 传给旧版 _ModuleContainerInitializer 的 loading 不带 _loadingKey，防止多 wrapper 并发渲染冲突。
      initializer = _MInitializer(
        moduleContainer: _core,
        exposeRunnerScope: false,
        loading: (_) => keyedLoading,
        onSuccess: (_) => _MInitializer(
          loading: (_) => keyedLoading,
          onSuccess: (_) => _ModuleContainerInitializer(
            moduleContainer: container,
            loading: rawLoading,
            child: widget.child,
          ),
          moduleContainer: container,
        ),
      );
    }
    // 最外层 scope 仅提供容器标识（runner 为 null），确保 loading 阶段及等待 core 期间也可查找到当前容器。
    return _ModuleContainerScope(
      moduleContainer: container,
      child: initializer,
    );
  }
}

/// 在 Widget 树中向子孙节点暴露当前 [ModuleContainer] 及可选的初始化执行器 [runner]。
class _ModuleContainerScope extends InheritedWidget {
  final ModuleContainer moduleContainer;
  final _ModuleContainerInitRunner? runner;

  const _ModuleContainerScope({
    required this.moduleContainer,
    required super.child,
    this.runner,
  });

  @override
  bool updateShouldNotify(covariant _ModuleContainerScope oldWidget) =>
      oldWidget.moduleContainer != moduleContainer ||
      oldWidget.runner != runner;
}

/// 基于 [BuildContext] 向上查找所属 [ModuleContainer] 的扩展方法。
extension BuildContextModuleContainerExt on BuildContext {
  /// 从当前 Widget 树向上查找最近的 [ModuleContainer]。
  ///
  /// - 不传 [containerId] 时，返回最近的祖先 [ModuleContainer]（找不到则返回 `null`）。
  /// - 传入 [containerId] 时，按由近到远的顺序在祖先 [ModuleContainerInitializer] 中查找匹配的容器；
  ///   未找到或 [containerId] 为空时返回 `null`。
  ///
  /// 若需要在祖先链未命中时回退到全局注册表，可配合 `Module.getModuleContainer(containerId)` 使用。
  ModuleContainer? findModuleContainer([String? containerId]) {
    if (containerId == null) {
      return getInheritedWidgetOfExactType<_ModuleContainerScope>()
          ?.moduleContainer;
    }

    if (containerId.isEmpty) return null;

    ModuleContainer? found;
    visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is _ModuleContainerScope &&
          widget.moduleContainer.id == containerId) {
        found = widget.moduleContainer;
        return false;
      }
      return true;
    });
    return found;
  }

  /// 获取当前 Widget 树中最近的 [ModuleContainer]。
  ///
  /// 若指定了 [containerId]，则按由近到远的顺序查找对应容器；未找到时抛出 [StateError]。
  ModuleContainer getModuleContainer([String? containerId]) {
    final container = findModuleContainer(containerId);
    if (container != null) return container;
    if (containerId == null || containerId.isEmpty) {
      throw StateError('No ModuleContainer found in ancestor widget tree');
    }
    throw StateError('ModuleContainer not found: $containerId');
  }
}

/// 按逆序包裹所有旧版 `module.initializer`（Widget 包装式初始化器）的兼容组件。
class _ModuleContainerInitializer extends StatefulWidget {
  final _ModuleContainer moduleContainer;
  final Widget loading;
  final Widget child;

  const _ModuleContainerInitializer(
      {required this.moduleContainer,
      required this.loading,
      required this.child});

  @override
  State<_ModuleContainerInitializer> createState() =>
      _ModuleContainerInitializerState();
}

class _ModuleContainerInitializerState
    extends State<_ModuleContainerInitializer> {
  _ModuleContainer get _container => widget.moduleContainer;

  @override
  Widget build(BuildContext context) {
    final mis = List.unmodifiable(_container._allModuleInitializers.reversed);
    var result = widget.child;
    for (final wrapper in mis) {
      result = _ModuleInitializerWrapper(
          key: ValueKey(wrapper),
          wrapper: wrapper,
          loading: widget.loading,
          child: result);
    }
    return result;
  }
}

/// 单个旧版 `MInitializer` 包装节点，以 [wrapper] 实例作为 key 保持子树稳定。
class _ModuleInitializerWrapper extends StatelessWidget {
  final Widget child;
  final Widget loading;

  final Widget Function(Widget loading, Widget child) wrapper;

  const _ModuleInitializerWrapper(
      {super.key,
      required this.wrapper,
      required this.loading,
      required this.child});

  @override
  Widget build(BuildContext context) {
    return wrapper(loading, child);
  }
}
