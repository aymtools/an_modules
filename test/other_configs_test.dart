import 'package:an_modules/an_modules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Module Configurations (otherConfigs)', () {
    /// 测试跨已注册模块通过 Key 筛选并提取 otherConfigs 的属性值
    test('extracting otherConfigs by key across modules', () {
      const containerId = 'test_container_configs';

      final module1 = Module(
        name: 'mod1',
        otherConfigs: {'priority': 10, 'title': 'First'},
      );
      final module2 = Module(
        name: 'mod2',
        otherConfigs: {'priority': 20, 'title': 'Second'},
      );
      final module3 = Module(
        name: 'mod3',
        otherConfigs: {'other': 'none'},
      );

      Module.registerModule(module: module1, containerId: containerId);
      Module.registerModule(module: module2, containerId: containerId);
      Module.registerModule(module: module3, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      // 触发容器初始化以加载模块配置
      container.generateRouters;

      final priorities = container.getAllModulesOtherConfigByKey<int>('priority');
      expect(priorities, equals([10, 20]));

      final namedConfigs = container.getAllModulesOtherConfigByKey2<String>('title');
      expect(namedConfigs.length, equals(2));
      expect(namedConfigs[0].moduleName, equals('mod1'));
      expect(namedConfigs[0].configs, equals('First'));
      expect(namedConfigs[1].moduleName, equals('mod2'));
      expect(namedConfigs[1].configs, equals('Second'));
    });
  });
}
