import 'package:an_modules/an_modules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Topological Sorting & Dependency Resolution', () {
    /// 测试模块是否根据必须依赖（requiredDependencies）和可选依赖（optionalDependencies）按拓扑顺序初始化
    test('modules are initialized based on required and optional dependencies', () {
      const containerId = 'test_container_sort';

      final moduleA = Module(name: 'module_a');
      final moduleB = Module(
        name: 'module_b',
        requiredDependencies: ['module_a'],
      );
      final moduleC = Module(
        name: 'module_c',
        requiredDependencies: ['module_b'],
        optionalDependencies: ['module_a'],
      );

      Module.registerModule(module: moduleC, containerId: containerId);
      Module.registerModule(module: moduleA, containerId: containerId);
      Module.registerModule(module: moduleB, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      // 触发容器初始化
      container.generateRouters;

      final moduleNames = container.getModulesNames();
      expect(moduleNames, equals(['module_a', 'module_b', 'module_c']));
    });

    /// 测试缺失必须依赖时在初始化过程中抛出 StateError
    test('missing required dependency throws StateError during initialization', () {
      const containerId = 'test_container_missing';
      final module = Module(
        name: 'feature',
        requiredDependencies: ['non_existent_dep'],
      );

      Module.registerModule(module: module, containerId: containerId);
      final container = Module.getModuleContainer(containerId)!;
      expect(
        () => container.generateRouters,
        throwsA(isA<StateError>()),
      );
    });

    /// 测试存在循环依赖（A -> B -> A）时在初始化过程中抛出 StateError
    test('circular dependency throws StateError during initialization', () {
      const containerId = 'test_container_cycle';
      final moduleA = Module(
        name: 'node_a',
        requiredDependencies: ['node_b'],
      );
      final moduleB = Module(
        name: 'node_b',
        requiredDependencies: ['node_a'],
      );

      Module.registerModule(module: moduleA, containerId: containerId);
      Module.registerModule(module: moduleB, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      expect(
        () => container.generateRouters,
        throwsA(isA<StateError>()),
      );
    });
  });
}
