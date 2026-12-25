part of 'modules.dart';

/// 模块容器内部 mixin 的公共基类契约。
///
/// 该基类仅持有容器初始化后聚合的路由元数据（解析器、页面构建器、自定义路由），
/// 不保存任何运行时挂载上下文或初始化执行状态，确保容器与执行器彻底解耦。
mixin _ModuleContainerBase on ModuleContainer {
  /// 当前容器内所有已注册模块提供的路由解析器列表（按拓扑排序顺序收集）。
  final List<MRouteParser> _allModuleRouteParsers = [];

  /// 当前容器内所有模块页面构建器（key 为路由名，value 已应用 `pageWrapper` 与资源隔离包装）。
  final Map<String, MPageBuilder> _allModulePages = {};

  /// 当前容器内所有模块自定义 `PageRoute` 构建器（key 为路由名）。
  final Map<String, MPageRouteBuilder> _allModuleRoutes = {};

  /// 容器是否已完成过一次成功的初始化（拓扑排序与路由元数据聚合）。
  bool get _isInitialized;

  /// 触发容器元信息初始化（幂等；由各 mixin 协作完成）。
  @mustCallSuper
  void _initialize() {}

  /// 在模块拓扑排序并完成元信息收集前的钩子，用于执行容器级约束校验（如 `core` 校验）。
  @mustCallSuper
  void _onInitialized(List<Module> modules) {}

  /// 对当前容器内的所有模块进行环检测与拓扑排序。
  List<Module> sortModules();
}
