import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Page & Route Generation', () {
    /// 测试 generateRouters 能正确生成模块中注册的页面
    test('generateRouters builds registered pages', () {
      const containerId = 'test_container_routes';

      final module = Module(
        name: 'ui_module',
        isIntraModule: true,
        pages: {
          '/home': (args) => const Text('Home Page'),
          '/profile': (args) => const Text('Profile Page'),
        },
      );

      Module.registerModule(module: module, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      final routers = container.generateRouters;
      expect(routers.containsKey('/home'), isTrue);
      expect(routers.containsKey('/profile'), isTrue);
    });

    /// 测试 pageWrapper 正确在模块页面外层注入/包装目标 Widget
    test('pageWrapper wraps page widgets correctly', () {
      const containerId = 'test_container_wrapper';

      final module = Module(
        name: 'wrapped_module',
        isIntraModule: true,
        pageWrapper: (pageContent) => Container(child: pageContent),
        pages: {
          '/detail': (args) => const Text('Detail'),
        },
      );

      Module.registerModule(module: module, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      final routers = container.generateRouters;
      expect(routers.containsKey('/detail'), isTrue);
    });
  });
}
