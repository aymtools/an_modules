part of 'modules.dart';

/// 容器挂载点上下文句柄，用于区分同一容器的多处并发挂载实例。
class _ContainerContextHandle {
  final BuildContext context;

  _ContainerContextHandle(this.context);
}

/// 维护每个容器当前处于挂载状态的 [BuildContext] 列表。
///
/// 仅用于兼容未绑定固定 `context` 的 [ModuleContainer.generateRouteFactory]；
/// 多处挂载时按 LIFO 顺序返回最近挂载且仍然 `mounted` 的上下文。
class _ContainerContextRegistry {
  static final Map<ModuleContainer, List<_ContainerContextHandle>> _handles =
      {};

  /// 注册一个新的挂载点上下文句柄。
  static _ContainerContextHandle register(
    ModuleContainer container,
    BuildContext context,
  ) {
    final handle = _ContainerContextHandle(context);
    _handles.putIfAbsent(container, () => []).add(handle);
    return handle;
  }

  /// 注销挂载点上下文句柄；当容器已无活跃挂载时清理对应的 Map 条目。
  static void unregister(
    ModuleContainer container,
    _ContainerContextHandle handle,
  ) {
    final list = _handles[container];
    if (list == null) return;
    list.remove(handle);
    if (list.isEmpty) {
      _handles.remove(container);
    }
  }

  /// 获取指定容器当前最新的有效（`mounted`）上下文；若无则返回 `null`。
  static BuildContext? activeContextOf(ModuleContainer container) {
    final list = _handles[container];
    if (list == null) return null;
    for (var i = list.length - 1; i >= 0; i--) {
      final ctx = list[i].context;
      if (ctx.mounted) {
        return ctx;
      }
    }
    return null;
  }
}

/// 负责容器页面映射、路由解析拦截与路由工厂生成的 mixin。
mixin _ModuleContainerRoutes on _ModuleContainerBase {
  /// 默认页面路由生成器；运行时动态读取，因此修改后对已缓存的 RouteFactory 仍生效。
  MPageRouteGenerator<dynamic> _defaultPageRouteGenerator =
      defaultPageRouteGenerator;

  /// 缓存 [generateRouteFactory] 返回的闭包实例，避免重复创建。
  RouteFactory? _cachedRouteFactory;

  /// 设置默认的页面路由生成器。
  @override
  set pageRouteGenerator(MPageRouteGenerator generator) {
    _defaultPageRouteGenerator = generator;
  }

  /// 当无法使用 [generateRouteFactory] 时使用；不包含自定义路由与路由解析拦截。
  @override
  Map<String, WidgetBuilder> get generateRouters {
    _initialize();
    final Map<String, WidgetBuilder> routes = {};
    for (final module in _allModulePages.entries) {
      routes[module.key] = (_) => Builder(
          builder: (context) =>
              module.value(ModalRoute.of(context)?.settings.arguments));
    }
    return routes;
  }

  /// 获取模块路由生成器（内部缓存闭包实例）。
  ///
  /// 使用本属性时无需再使用 [generateRouters]，内部已包含全部注册页面与路由解析逻辑。
  @override
  RouteFactory get generateRouteFactory {
    _initialize();
    return _cachedRouteFactory ??= _buildRouteFactory();
  }

  /// 创建绑定到指定 [navigatorKey] 的路由生成器，推荐在嵌套 [Navigator] 中使用。
  ///
  /// 每次执行路由解析时动态读取 `navigatorKey.currentContext`，
  /// 以确保 `routeParser` 收到当前挂载点对应的 [BuildContext]。
  @override
  RouteFactory generateRouteFactoryOf(GlobalKey<NavigatorState> navigatorKey) {
    _initialize();
    return _buildRouteFactory(
      contextProvider: () => navigatorKey.currentContext,
    );
  }

  /// 构建实际的 [RouteFactory] 闭包。
  ///
  /// 当传入 [contextProvider] 时每次解析动态读取其返回的 [BuildContext]（如 `navigatorKey.currentContext`）；
  /// 否则从 [_ContainerContextRegistry] 查询当前容器最新活跃的上下文。
  RouteFactory _buildRouteFactory({
    BuildContext? Function()? contextProvider,
  }) {
    return (RouteSettings settings) {
      RouteSettings? config;
      if (_allModuleRouteParsers.isNotEmpty) {
        final context = contextProvider != null
            ? contextProvider()
            : _ContainerContextRegistry.activeContextOf(this);
        if (context == null) {
          throw StateError(
            'No active BuildContext available for route parsers in container: $id',
          );
        }
        if (!context.mounted) {
          throw StateError(
            'BuildContext is no longer mounted for route parsers in container: $id',
          );
        }

        // 执行一轮解析器链；一旦某个解析器改写了 RouteSettings（名称、参数或类型变化），立即返回新结果。
        RouteSettings? parsing(RouteSettings settings) {
          RouteSettings? result;
          for (var parser in _allModuleRouteParsers) {
            result = parser(context, settings);
            if (result != null &&
                (result.name != settings.name ||
                    result.arguments != settings.arguments ||
                    result.runtimeType != settings.runtimeType)) {
              return result;
            }
          }
          return null;
        }

        // 若发生了路由重定向/转换，需重新执行全部解析器，同时用 visited 防止循环转换死循环。
        RouteSettings? tmp = settings;
        final visited = <({String? name, Object? arguments, Type type})>{};
        while (tmp != null) {
          final key = (
            name: tmp.name,
            arguments: tmp.arguments,
            type: tmp.runtimeType,
          );
          if (!visited.add(key)) {
            throw StateError(
              'Circular route parsing detected for route: ${tmp.name}',
            );
          }
          config = tmp;
          tmp = parsing(tmp);
        }
      }
      config ??= settings;

      final String? name = config.name;
      if (name == null) return null;
      final arguments = config.arguments;
      final MPageRouteBuilder? builder = _allModuleRoutes[name];
      if (builder != null) {
        // 优先使用模块自定义的 PageRoute 构建器，页面内容仍由 pages 提供（未注册页面时退化为空占位）。
        Widget content = const SizedBox.shrink();
        if (_allModulePages.containsKey(name)) {
          content = _allModulePages[name]!(arguments);
        }
        final route = builder(arguments, content);
        assert(route.settings.name == name);
        return route;
      } else if (_allModulePages.containsKey(name)) {
        Widget content = _allModulePages[name]!(arguments);
        return _defaultPageRouteGenerator(config, content);
      }
      return null;
    };
  }
}
