import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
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
    test('custom properties including isIntraModule are assigned correctly',
        () {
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

    /// 测试传入的依赖列表与页面/路由映射会被防御性拷贝为不可变集合
    test('module dependencies and route maps are unmodifiable snapshots', () {
      final reqDeps = <String>['dep_a'];
      final optDeps = <String>['dep_b'];
      final pages = <String, MPageBuilder>{
        '/a': (_) => const SizedBox.shrink(),
      };
      final routes = <String, MPageRouteBuilder>{};

      final module = Module(
        name: 'immutable_module',
        requiredDependencies: reqDeps,
        optionalDependencies: optDeps,
        pages: pages,
        routes: routes,
      );

      reqDeps.add('mutated');
      optDeps.add('mutated');
      pages['/mutated'] = (_) => const SizedBox.shrink();

      expect(module.requiredDependencies, equals(['dep_a']));
      expect(module.optionalDependencies, equals(['dep_b']));
      expect(module.pages.keys, equals(['/a']));

      expect(
        () => module.requiredDependencies.add('x'),
        throwsUnsupportedError,
      );
      expect(
        () => module.optionalDependencies.add('x'),
        throwsUnsupportedError,
      );
      expect(
        () => module.pages['/x'] = (_) => const SizedBox.shrink(),
        throwsUnsupportedError,
      );
      expect(
        () => module.routes['/x'] = (_, child) =>
            PageRouteBuilder(pageBuilder: (_, __, ___) => child),
        throwsUnsupportedError,
      );
    });
  });
}
