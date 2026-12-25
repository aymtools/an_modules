part of 'modules.dart';

/// [Module] 的默认不可变实现。
///
/// 在构建时对依赖列表、页面映射与路由映射做只读拷贝，防止外部在注册后意外篡改元数据。
final class _Module implements Module {
  _Module({
    required this.name,
    this.isIntraModule = false,
    List<String>? requiredDependencies,
    List<String>? optionalDependencies,
    this.initializer,
    this.simpleInitializer,
    this.onceInitializer,
    Map<String, MPageBuilder>? pages,
    this.pageWrapper,
    Map<String, MPageRouteBuilder>? routes,
    this.routeParser,
    MInitializerExecutor? initializerExecutor,
    this.initializerErrorBuilder,
    this.otherConfigs = const {},
  })  : requiredDependencies = requiredDependencies == null
            ? const []
            : List.unmodifiable(requiredDependencies),
        optionalDependencies = optionalDependencies == null
            ? const []
            : List.unmodifiable(optionalDependencies),
        pages = pages == null ? const {} : Map.unmodifiable(pages),
        routes = routes == null ? const {} : Map.unmodifiable(routes),
        _initializerExecutor = initializerExecutor;

  @override
  final String name;

  @override
  final bool isIntraModule;

  @override
  final List<String> optionalDependencies;

  @override
  final List<String> requiredDependencies;

  @override
  final MInitializer? initializer;

  @override
  final MSInitializer? simpleInitializer;

  @override
  final MSInitializer? onceInitializer;

  @override
  final Map<String, MPageBuilder> pages;

  @override
  final MPageWrapper? pageWrapper;

  @override
  final Map<String, MPageRouteBuilder> routes;

  @override
  final MRouteParser? routeParser;

  final MInitializerExecutor? _initializerExecutor;

  /// 模块附带的自定义扩展配置，初始化后可通过容器扩展方法查询。
  final Map<String, Object?> otherConfigs;

  /// 标记旧版 `onceInitializer` 是否仍需执行（仅在成功返回后置为 `false`，确保异常重试不跳过）。
  bool _onceNeedCall = true;

  /// 获取初始化执行器。
  ///
  /// 优先返回显式配置的 [initializerExecutor]；否则将已废弃的
  /// [onceInitializer] 与 [simpleInitializer] 自动适配为统一的异步执行器。
  @override
  MInitializerExecutor? get initializerExecutor {
    if (_initializerExecutor != null) return _initializerExecutor;
    MInitializerExecutor? result;

    if (onceInitializer != null) {
      result = (attempt) async {
        if (_onceNeedCall) {
          onceInitializer!(attempt.context);
          // 必须在调用成功后再关闭标记，避免首次抛出异常时重试被跳过。
          _onceNeedCall = false;
        }
        if (simpleInitializer != null) {
          simpleInitializer!(attempt.context);
        }
      };
    } else if (simpleInitializer != null) {
      result = (attempt) async {
        simpleInitializer!(attempt.context);
      };
    }
    return result;
  }

  @override
  final MInitializerErrorBuilder? initializerErrorBuilder;
}
