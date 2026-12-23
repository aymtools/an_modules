import 'package:an_modules/an_modules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Module Registration & Container Management', () {
    /// 测试将模块注册到特定容器，并验证模块存在性检查
    test('registering module to container', () {
      const containerId = 'test_container_1';
      final module = Module(name: 'auth_module');
      Module.registerModule(module: module, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      expect(container.hasModule('auth_module'), isTrue);
      expect(container.hasModule('non_existent'), isFalse);
    });

    /// 测试通过 Module.registerModule 注册到自定义 containerId 及其获取
    test('registering to custom containerId via Module.registerModule', () {
      const containerId = 'custom_container';
      final module = Module(name: 'payment_module');

      Module.registerModule(module: module, containerId: containerId);

      expect(Module.hasModuleContainer(containerId), isTrue);
      final container = Module.getModuleContainer(containerId);
      expect(container, isNotNull);
      expect(container!.hasModule('payment_module'), isTrue);
    });

    /// 测试在一个容器内重复注册同名模块时抛出 StateError
    test('registering duplicate module throws StateError', () {
      const containerId = 'test_container_duplicate';
      final module1 = Module(name: 'duplicated');
      final module2 = Module(name: 'duplicated');

      Module.registerModule(module: module1, containerId: containerId);
      final container = Module.getModuleContainer(containerId)!;
      expect(
        () => container.register(module2),
        throwsA(isA<StateError>()),
      );
    });
  });
}
