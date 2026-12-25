import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'material_support.dart';

part 'container.dart';

part 'container_base.dart';

part 'container_core.dart';

part 'container_initializer.dart';

part 'container_module_initializer.dart';

part 'container_routes.dart';

part 'container_sorted.dart';

part 'modular.dart';

part 'routes.dart';

part 'widgets.dart';

/// 路由页面构建器签名，[arguments] 为 `RouteSettings.arguments`。
typedef MPageBuilder = Widget Function(Object? arguments);

/// 统一的模块页面包装器签名，仅作用于由 [MPageBuilder] 生成的页面内容，不作用于直接生成的路由。
typedef MPageWrapper = Widget Function(Widget pageContent);

/// 自定义 `PageRoute` 构建器签名，[pageContent] 仍由 [MPageBuilder] 提供。
typedef MPageRouteBuilder<T> = PageRoute<T> Function(
    Object? arguments, Widget pageContent);

/// 旧版 UI 阻塞式初始化器签名，会插入在生成 `Navigator` 之前。
/// [loading] 为加载期间展示的统一占位 Widget。
typedef MInitializer = Widget Function(Widget loading, Widget child);

/// 旧版简易同步初始化器签名。
typedef MSInitializer = void Function(BuildContext context);

/// 路由解析器签名；返回 `null` 表示当前模块不关心该路由。
///
/// 若返回新的 [RouteSettings]（名称、参数或类型变化），将重新执行全部解析器，请避免循环转换。
/// [context] 来自挂载的 `ModuleContainerInitializer`，并非 `Navigator` 或 `Route` 上下文，请勿调用路由相关 API。
typedef MRouteParser = RouteSettings? Function(
    BuildContext context, RouteSettings settings);

/// 默认页面路由生成器签名，用于将 [content] 包装为具体的 [PageRoute]。
typedef MPageRouteGenerator<T> = PageRoute<T> Function(
    RouteSettings settings, Widget content);

/// 业务模块声明抽象类。
///
/// 描述模块的依赖关系、页面/路由、初始化器与自定义扩展配置：
/// - [name] 模块名称（同时作为非内置模块的 package 资源前缀）。
/// - [requiredDependencies] 必选依赖模块名列表。
/// - [optionalDependencies] 可选依赖模块名列表。
/// - [pages] 模块内页面映射。
/// - [pageWrapper] 模块级页面包装器（例如注入 ViewModel / Provider / Theme）。
/// - [routes] 模块内自定义 `PageRoute` 构建器映射。
/// - [routeParser] 路由解析器，路由解析时会对容器内所有模块的解析器依次调用。
/// - [initializer] **已过时**：旧版 Widget 包装式初始化器。
/// - [simpleInitializer] **已过时**：简易同步初始化器（配置 [initializerExecutor] 时忽略）。
/// - [onceInitializer] **已过时**：单次同步初始化器（配置 [initializerExecutor] 时忽略）。
/// - [initializerExecutor] 推荐的异步/同步初始化执行器，按拓扑依赖自动调度。
/// - [initializerErrorBuilder] 初始化失败时的错误 UI 与重试/忽略控制器；为空时默认忽略错误继续执行。
abstract final class Module {
  /// 模块名称。
  String get name;

  /// 是否为内置模块（直接集成在宿主容器内，不需要注入模块级 `AssetBundle` 资源隔离）。
  bool get isIntraModule;

  /// 必选依赖模块名列表。
  List<String> get requiredDependencies => [];

  /// 可选依赖模块名列表。
  List<String> get optionalDependencies => [];

  /// 模块内注册的全部页面。
  Map<String, MPageBuilder> get pages;

  /// 当前模块内的统一页面包装器。
  MPageWrapper? get pageWrapper => null;

  /// 模块内自定义的 `PageRoute` 构建器映射。
  Map<String, MPageRouteBuilder> get routes => {};

  /// 旧版 Widget 包装式模块初始化器。
  MInitializer? get initializer;

  /// 旧版简易同步初始化器。
  MSInitializer? get simpleInitializer;

  /// 旧版单次同步初始化器。
  MSInitializer? get onceInitializer;

  /// 当前模块的路由解析器。
  MRouteParser? get routeParser => null;

  /// 模块初始化执行器，支持返回 `FutureOr<void>`。
  MInitializerExecutor? get initializerExecutor;

  /// 初始化失败时的错误 UI 构建器；未设置时忽略错误并继续执行后续初始化。
  MInitializerErrorBuilder? get initializerErrorBuilder;

  /// 创建一个默认不可变 [Module] 配置实例。
  ///
  /// - [name] packageName，用于非内置模块的 `assets/` 自动加前缀。
  /// - [isIntraModule] 为 `true` 时跳过 `AssetBundle` 包装。
  /// - [requiredDependencies] / [optionalDependencies] 依赖模块名列表。
  /// - [pages] / [pageWrapper] / [routes] / [routeParser] 页面与路由配置。
  /// - [initializer] / [simpleInitializer] / [onceInitializer] **已过时**。
  /// - [initializerExecutor] 推荐的初始化执行器；若配置了 [initializerErrorBuilder] 的重试，需保证可重入。
  /// - [otherConfigs] 自定义模块元数据映射。
  factory Module({
    required String name,
    bool isIntraModule = false,
    List<String>? requiredDependencies,
    List<String>? optionalDependencies,
    Map<String, MPageBuilder>? pages,
    MPageWrapper? pageWrapper,
    Map<String, MPageRouteBuilder>? routes,
    @Deprecated('use initializerExecutor, v1.2.0') MInitializer? initializer,
    @Deprecated('use initializerExecutor, v1.2.0')
    MSInitializer? simpleInitializer,
    @Deprecated('use initializerExecutor, v1.2.0')
    MSInitializer? onceInitializer,
    MRouteParser? routeParser,
    MInitializerExecutor? initializerExecutor,
    MInitializerErrorBuilder? initializerErrorBuilder,
    Map<String, Object?>? otherConfigs,
  }) =>
      _Module(
        name: name,
        isIntraModule: isIntraModule,
        requiredDependencies: requiredDependencies,
        optionalDependencies: optionalDependencies,
        initializer: initializer,
        simpleInitializer: simpleInitializer,
        onceInitializer: onceInitializer,
        pages: pages,
        pageWrapper: pageWrapper,
        routes: routes,
        routeParser: routeParser,
        initializerExecutor: initializerExecutor,
        initializerErrorBuilder: initializerErrorBuilder,
        otherConfigs: otherConfigs ?? {},
      );

  /// 将模块注册到指定 [containerId] 对应的容器中（默认注册到 `app` 根容器）。
  static void registerModule(
      {required Module module, String containerId = kAppContainerId}) {
    _ModuleContainer._getOrCreate(containerId).register(module);
  }

  /// 注册子模块；已过时，请改用 [registerModule] 并指定 [containerId]。
  @Deprecated('use registerModule')
  static void registerSubModule(
      {required String subModuleName, required Module module}) {
    assert(subModuleName.isNotEmpty, 'Use registerModule');
    registerModule(module: module, containerId: subModuleName);
  }

  /// 获取已注册的子容器；已过时，请改用 [getModuleContainer]。
  @Deprecated('use getModuleContainer')
  static ModuleContainer? getSubModule(String subModuleName) =>
      getModuleContainer(subModuleName);

  /// 从全局注册表获取指定 [containerId] 的模块容器；不存在则返回 `null`。
  static ModuleContainer? getModuleContainer(String containerId) {
    return _ModuleContainer._getOrNull(containerId);
  }

  /// 判断子容器是否已注册；已过时，请改用 [hasModuleContainer]。
  @Deprecated('use hasModuleContainer')
  static bool hasSubModule(String subModuleName) =>
      hasModuleContainer(subModuleName);

  /// 判断指定 [containerId] 的模块容器是否已注册。
  static bool hasModuleContainer(String containerId) {
    return _ModuleContainer._hasContainer(containerId);
  }

  /// 获取全局唯一的 `app` 根模块容器。
  static ModuleContainer get app => _app;
}

/// 保持旧版兼容；推荐使用 [Module.app]。
@Deprecated('use Module.app')
ModuleContainer get app => _app;

/// `app`（根）`ModuleContainer` 的全局唯一标识。
const String kAppContainerId = "app";

/// 模块合集管理器，负责模块的 append-only 注册、依赖排序与路由工厂生成。
abstract class ModuleContainer {
  /// 当前容器唯一标识。
  String get id;

  /// 向当前容器注册一个模块（仅在初始化前允许）。
  void register(Module module);

  /// 判断当前容器是否已注册指定名称的模块。
  bool hasModule(String moduleName);

  /// 设置默认的页面路由生成器。
  set pageRouteGenerator(MPageRouteGenerator generator);

  /// 当无法使用 [generateRouteFactory] 时使用的简易页面路由表（不包含自定义路由和解析拦截）。
  Map<String, WidgetBuilder> get generateRouters;

  /// 获取模块路由生成器（已缓存闭包实例）；使用时无需再配置 [generateRouters]。
  RouteFactory get generateRouteFactory;

  /// 创建绑定到指定 [navigatorKey] 的路由生成器，推荐在嵌套 [Navigator] 中使用。
  ///
  /// 每次执行路由解析时动态读取 `navigatorKey.currentContext`，
  /// 以确保 `routeParser` 收到当前挂载点对应的 [BuildContext]。
  RouteFactory generateRouteFactoryOf(GlobalKey<NavigatorState> navigatorKey);

  ModuleContainer._();

  /// 旧版构造方法，仅用于向后兼容；对 `app` 与 `core` 返回全局单例。
  @Deprecated('will remove')
  factory ModuleContainer({String id = kAppContainerId}) {
    if (id == kAppContainerId) return _app;
    if (id == kCoreContainerId) return _core;
    return _ModuleContainer._(id: id);
  }

  /// 保持旧版 API 兼容，等价于 [register]。
  void registerModule(Module module) => register(module);

  /// 设置当前容器的父容器 id（仅允许在初始化前设置一次）。
  set parentContainerId(String containerId);

  /// 获取按拓扑排序后的已注册模块名列表（需在容器初始化完成后调用）。
  List<String> getModulesNames();

  /// 获取指定模块的扩展配置 `otherConfigs`（需在容器初始化完成后调用）。
  Map<String, Object?> getModuleOtherConfigs(String moduleName);
}

/// 跨模块提取与转换 `otherConfigs` 的便捷扩展方法。
extension ModuleContainerModulesOtherConfigByKeyExt on ModuleContainer {
  /// 根据 [key] 筛选当前容器所有已注册模块中的附属配置值列表。
  List<T> getAllModulesOtherConfigByKey<T>(
    String key, {
    T Function(Map<String, dynamic>)? mapConvert,
    T Function(String)? strConvert,
    T? Function(Object)? convert,
  }) =>
      getAllModulesOtherConfigByKey2<T>(key,
              mapConvert: mapConvert, strConvert: strConvert, convert: convert)
          .map((e) => e.configs)
          .toList();

  /// 根据 [key] 筛选当前容器所有已注册模块中的附属配置，并附带所属 `moduleName`。
  List<({String moduleName, T configs})> getAllModulesOtherConfigByKey2<T>(
    String key, {
    T Function(Map<String, dynamic>)? mapConvert,
    T Function(String)? strConvert,
    T? Function(Object)? convert,
  }) {
    return getModulesNames()
        .map((e) => (e, getModuleOtherConfigs(e)[key]))
        .map((s) {
          final e = s.$2;
          final mName = s.$1;
          if (e is T) return (moduleName: mName, configs: e);
          if (e == null) return null;

          if (e is Map<String, dynamic> && mapConvert != null) {
            try {
              return (moduleName: mName, configs: mapConvert(e));
            } catch (err) {
              assert(false,
                  'Module $mName otherConfig $key mapConvert to $T error: $err');
            }
          }
          if (e is String && strConvert != null) {
            try {
              return (moduleName: mName, configs: strConvert(e));
            } catch (err) {
              assert(false,
                  'Module $mName otherConfig $key strConvert to $T error: $err');
            }
          }
          if (convert != null) {
            try {
              final r = convert(e);
              if (r != null) return (moduleName: mName, configs: r);
            } catch (err) {
              assert(false,
                  'Module $mName otherConfig $key convert to $T error: $err');
            }
          }
          return null;
        })
        .whereType<({String moduleName, T configs})>()
        .toList();
  }
}
