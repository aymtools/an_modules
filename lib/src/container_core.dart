part of 'modules.dart';

/// `core` 核心容器的全局唯一标识。
const String kCoreContainerId = "core";

/// 全局唯一的 `core` 核心容器实例。
///
/// 所有普通容器与 `app` 容器在初始化时都会先确保 `core` 已完成初始化；
/// 其运行会话 `_coreInitSession` 采用 `persistent: true`，保证整个进程内只执行一次。
final _ModuleContainer _core = _CoreModuleContainer._();

/// `core` 核心容器实现。
///
/// 仅用于承载全局基础能力（SDK 初始化、基础服务等），不允许声明 UI 页面、路由、
/// 旧版 Widget 包装初始化器或路由解析器，且不存在父容器。
class _CoreModuleContainer extends _ModuleContainer {
  _CoreModuleContainer._() : super._(id: kCoreContainerId);

  @override
  void _onInitialized(List<Module> modules) {
    super._onInitialized(modules);
    // 在 debug 模式下强制校验 core 模块不得携带 UI 与路由相关配置。
    assert(() {
      for (var module in modules) {
        if (module.routes.isNotEmpty) {
          throw StateError('Core module cannot have routes: ${module.name}');
        }
        if (module.pages.isNotEmpty) {
          throw StateError('Core module cannot have pages: ${module.name}');
        }
        if (module.initializer != null) {
          throw StateError(
              'Core module cannot have initializer: ${module.name}');
        }
        if (module.routeParser != null) {
          throw StateError(
              'Core module cannot have routeParser: ${module.name}');
        }
      }
      return true;
    }());
  }

  /// `core` 位于容器层级最顶层，恒无父容器。
  @override
  _ModuleContainer? get _parentContainer => null;

  /// `core` 禁止设置父容器。
  @override
  set parentContainerId(String containerId) {
    throw StateError('CoreModuleContainer cannot have a parent');
  }
}
