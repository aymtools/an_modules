import 'package:an_modules/an_modules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Module Properties & Instantiation', () {
    /// 测试 Module 默认属性设置是否符合预期
    test('default properties are set correctly', () {
      final module = Module(
        name: 'test_module',
      );

      expect(module.name, equals('test_module'));
      expect(module.isIntraModule, isFalse);
      expect(module.requiredDependencies, isEmpty);
      expect(module.optionalDependencies, isEmpty);
      expect(module.pages, isEmpty);
      expect(module.routes, isEmpty);
      expect(module.pageWrapper, isNull);
      expect(module.initializerExecutor, isNull);
    });

    /// 测试自定义属性（包括 isIntraModule、依赖关系及扩展配置）是否正确赋值
    test('custom properties including isIntraModule are assigned correctly', () {
      final module = Module(
        name: 'internal_module',
        isIntraModule: true,
        requiredDependencies: ['dep_a'],
        optionalDependencies: ['dep_b'],
        otherConfigs: {'key': 'value'},
      );

      expect(module.name, equals('internal_module'));
      expect(module.isIntraModule, isTrue);
      expect(module.requiredDependencies, contains('dep_a'));
      expect(module.optionalDependencies, contains('dep_b'));
    });
  });
}
