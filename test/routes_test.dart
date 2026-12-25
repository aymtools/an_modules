import 'package:an_modules/an_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _MarkerScope extends InheritedWidget {
  const _MarkerScope({required super.child});

  @override
  bool updateShouldNotify(covariant _MarkerScope oldWidget) => false;
}

class _CustomPageRoute<T> extends PageRouteBuilder<T> {
  _CustomPageRoute({
    required RouteSettings settings,
    required Widget child,
  }) : super(
          settings: settings,
          pageBuilder: (_, __, ___) => child,
        );
}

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
    testWidgets('pageWrapper wraps rendered page widgets correctly',
        (tester) async {
      const containerId = 'test_container_wrapper';
      bool? hasMarker;

      final module = Module(
        name: 'wrapped_module',
        isIntraModule: true,
        pageWrapper: (pageContent) => _MarkerScope(child: pageContent),
        pages: {
          '/detail': (args) => Builder(
                builder: (context) {
                  hasMarker = context
                          .dependOnInheritedWidgetOfExactType<_MarkerScope>() !=
                      null;
                  return Text('Detail:$args');
                },
              ),
        },
      );

      Module.registerModule(module: module, containerId: containerId);

      final container = Module.getModuleContainer(containerId)!;
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/detail',
          onGenerateRoute: container.generateRouteFactory,
        ),
      );

      expect(hasMarker, isTrue);
      expect(find.text('Detail:null'), findsOneWidget);
    });

    /// 测试自定义 routes 与 pages 配合传递参数，且保留 pageWrapper
    testWidgets('custom route builder receives arguments and wrapped content',
        (tester) async {
      const containerId = 'test_container_custom_route';
      Object? routeArg;

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'custom_route_module',
          isIntraModule: true,
          pageWrapper: (content) => _MarkerScope(child: content),
          pages: {
            '/custom': (args) => Builder(
                  builder: (context) {
                    final hasMarker = context
                            .dependOnInheritedWidgetOfExactType<
                                _MarkerScope>() !=
                        null;
                    return Text('Custom:$args:$hasMarker');
                  },
                ),
          },
          routes: {
            '/custom': (args, content) {
              routeArg = args;
              return _CustomPageRoute(
                settings: RouteSettings(name: '/custom', arguments: args),
                child: content,
              );
            },
          },
        ),
      );

      final container = Module.getModuleContainer(containerId)!;
      final route = container.generateRouteFactory(
        const RouteSettings(name: '/custom', arguments: 42),
      );
      expect(route, isA<_CustomPageRoute<dynamic>>());
      expect(routeArg, 42);

      await tester.pumpWidget(
        MaterialApp(
          onGenerateRoute: container.generateRouteFactory,
          onGenerateInitialRoutes: (_) => [route!],
        ),
      );

      expect(find.text('Custom:42:true'), findsOneWidget);
    });

    /// 测试 generateRouteFactory 缓存后修改 pageRouteGenerator 依然实时生效
    test('updating pageRouteGenerator takes effect on cached route factory',
        () {
      const containerId = 'test_container_dynamic_generator';
      var customGeneratorCalls = 0;

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'dyn_gen_module',
          isIntraModule: true,
          pages: {
            '/dyn': (_) => const Text('Dyn'),
          },
        ),
      );

      final container = Module.getModuleContainer(containerId)!;
      final factory = container.generateRouteFactory;

      container.pageRouteGenerator = (settings, content) {
        customGeneratorCalls++;
        return _CustomPageRoute(settings: settings, child: content);
      };

      final route = factory(const RouteSettings(name: '/dyn'));
      expect(customGeneratorCalls, 1);
      expect(route, isA<_CustomPageRoute<dynamic>>());
    });
  });
}
