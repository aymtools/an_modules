import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Nested Navigation App with Sub-Containers', () {
    /// 模拟完整 Flutter App：
    /// - core 为全局依赖容器（整个 App 生命周期内仅初始化一次）
    /// - app 为根容器，包含多个页面：普通页、嵌套子容器 A 的两个不同页面、嵌套子容器 B 的页面
    /// - 同一个子容器 A 同时挂载在两个页面各自的嵌套 Navigator 中，互不冲突
    testWidgets(
      'app with multiple pages, nested Navigators, and shared sub-container',
      (tester) async {
        var coreExecCount = 0;
        var appExecCount = 0;
        var subAExecCount = 0;
        var subBExecCount = 0;

        ModuleContainer? homeNearest;
        ModuleContainer? flowAStep1Nearest;
        ModuleContainer? flowAStep1App;
        ModuleContainer? flowAStep2Nearest;
        ModuleContainer? flowAAltNearest;
        ModuleContainer? flowAAltApp;
        ModuleContainer? flowBNearest;
        ModuleContainer? flowBApp;

        var coreCompleted = false;
        final coreCompleter = Completer<void>();
        final appCompleter = Completer<void>();
        final subACompleters = <Completer<void>>[];

        // 1. 注册 core 全局依赖模块
        Module.registerModule(
          containerId: kCoreContainerId,
          module: Module(
            name: 'nested_app_core',
            initializerExecutor: (attempt) async {
              coreExecCount++;
              if (!coreCompleted) {
                await coreCompleter.future;
              }
            },
          ),
        );

        // 2. 注册 app 根容器模块（含多个页面，其中两个页面复用同一个子容器 sub_flow_a）
        Module.registerModule(
          containerId: kAppContainerId,
          module: Module(
            name: 'app_shared_mod',
            isIntraModule: true,
            initializerExecutor: (attempt) async {
              appExecCount++;
              await appCompleter.future;
            },
            pages: {
              '/': (_) => Builder(
                    builder: (context) {
                      homeNearest = context.findModuleContainer();
                      return Scaffold(
                        body: Column(
                          children: [
                            const Text('App Home'),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context).pushNamed('/plain'),
                              child: const Text('Go Plain'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context).pushNamed('/flow_a'),
                              child: const Text('Go Flow A'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context).pushNamed('/flow_b'),
                              child: const Text('Go Flow B'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              '/plain': (_) => Builder(
                    builder: (context) => Scaffold(
                      body: Column(
                        children: [
                          Text(
                            'Plain Page (${context.findModuleContainer()?.id})',
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Back From Plain'),
                          ),
                        ],
                      ),
                    ),
                  ),
              '/flow_a': (_) => _NestedContainerPage(
                    container: Module.getModuleContainer('sub_flow_a')!,
                    loadingLabel: 'Flow A Loading',
                    initialRoute: '/step1',
                  ),
              '/flow_a_alt': (_) => _NestedContainerPage(
                    container: Module.getModuleContainer('sub_flow_a')!,
                    loadingLabel: 'Flow A Alt Loading',
                    initialRoute: '/step2',
                    routeArguments: 'from_alt_page',
                  ),
              '/flow_b': (_) => _NestedContainerPage(
                    container: Module.getModuleContainer('sub_flow_b')!,
                    loadingLabel: 'Flow B Loading',
                    initialRoute: '/b_home',
                  ),
            },
          ),
        );

        // 3. 注册子容器 A（父容器为 app，依赖 app_shared_mod，含多个页面和 routeParser）
        Module.registerModule(
          containerId: 'sub_flow_a',
          module: Module(
            name: 'flow_a_mod',
            isIntraModule: true,
            requiredDependencies: ['app_shared_mod'],
            routeParser: (context, settings) {
              if (settings.name == '/shortcut') {
                return RouteSettings(
                  name: '/step2',
                  arguments: 'via_parser:${context.mounted}',
                );
              }
              return null;
            },
            initializerExecutor: (attempt) async {
              subAExecCount++;
              final completer = Completer<void>();
              subACompleters.add(completer);
              await completer.future;
            },
            pages: {
              '/step1': (_) => Builder(
                    builder: (context) {
                      flowAStep1Nearest = context.findModuleContainer();
                      flowAStep1App =
                          context.findModuleContainer(kAppContainerId);
                      return Scaffold(
                        body: Column(
                          children: [
                            const Text('Flow A Step 1'),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context).pushNamed('/shortcut'),
                              child: const Text('A Shortcut To Step 2'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pushNamed('/flow_a_alt'),
                              child: const Text('Open Flow A Alt Page'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pop(),
                              child: const Text('Close Flow A'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              '/step2': (args) => Builder(
                    builder: (context) {
                      if (args == 'from_alt_page') {
                        flowAAltNearest = context.findModuleContainer();
                        flowAAltApp =
                            context.findModuleContainer(kAppContainerId);
                      } else {
                        flowAStep2Nearest = context.findModuleContainer();
                      }
                      return Scaffold(
                        body: Column(
                          children: [
                            Text('Flow A Step 2 ($args)'),
                            ElevatedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Pop Step 2'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pop(),
                              child: const Text('Close Root Top'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            },
          ),
        );
        final subContainerA = Module.getModuleContainer('sub_flow_a')!;
        subContainerA.parentContainerId = kAppContainerId;

        // 4. 注册子容器 B（父容器为 app）
        Module.registerModule(
          containerId: 'sub_flow_b',
          module: Module(
            name: 'flow_b_mod',
            isIntraModule: true,
            requiredDependencies: ['app_shared_mod'],
            initializerExecutor: (attempt) async {
              subBExecCount++;
            },
            pages: {
              '/b_home': (_) => Builder(
                    builder: (context) {
                      flowBNearest = context.findModuleContainer();
                      flowBApp = context.findModuleContainer(kAppContainerId);
                      return Scaffold(
                        body: Column(
                          children: [
                            const Text('Flow B Home'),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pop(),
                              child: const Text('Close Flow B'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            },
          ),
        );
        final subContainerB = Module.getModuleContainer('sub_flow_b')!;
        subContainerB.parentContainerId = kAppContainerId;

        // 启动 App
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            initialRoute: '/',
            onGenerateRoute: Module.app.generateRouteFactory,
            builder: AppInitializer.builder(
              initializing: const Scaffold(
                body: Center(child: Text('App Initializing')),
              ),
            ),
          ),
        );

        expect(find.text('App Initializing'), findsOneWidget);
        expect(coreExecCount, equals(1));
        expect(appExecCount, equals(0));

        coreCompleted = true;
        coreCompleter.complete();
        await tester.pumpAndSettle();
        expect(appExecCount, equals(1));

        appCompleter.complete();
        await tester.pumpAndSettle();
        expect(find.text('App Home'), findsOneWidget);
        expect(identical(homeNearest, Module.app), isTrue);

        // 普通页面跳转与返回
        await tester.tap(find.text('Go Plain'));
        await tester.pumpAndSettle();
        expect(find.text('Plain Page (app)'), findsOneWidget);

        await tester.tap(find.text('Back From Plain'));
        await tester.pumpAndSettle();
        expect(find.text('App Home'), findsOneWidget);

        // 进入 /flow_a（嵌套 Navigator 使用 sub_flow_a）
        await tester.tap(find.text('Go Flow A'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Flow A Loading'), findsOneWidget);
        expect(subAExecCount, equals(1));

        subACompleters[0].complete();
        await tester.pumpAndSettle();
        expect(find.text('Flow A Step 1'), findsOneWidget);
        expect(identical(flowAStep1Nearest, subContainerA), isTrue);
        expect(identical(flowAStep1App, Module.app), isTrue);

        // 在 /flow_a 仍存活时，从根 Navigator 打开另一个复用 sub_flow_a 的页面 /flow_a_alt
        await tester.tap(find.text('Open Flow A Alt Page'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Flow A Alt Loading'), findsOneWidget);
        expect(subAExecCount, equals(2));

        subACompleters[1].complete();
        await tester.pumpAndSettle();
        expect(find.text('Flow A Step 2 (from_alt_page)'), findsOneWidget);
        expect(identical(flowAAltNearest, subContainerA), isTrue);
        expect(identical(flowAAltApp, Module.app), isTrue);

        // 关闭 /flow_a_alt 后，/flow_a 仍正常运行，子 Navigator 的 routeParser 有效
        await tester.tap(find.text('Close Root Top'));
        await tester.pumpAndSettle();
        expect(find.text('Flow A Step 1'), findsOneWidget);

        await tester.tap(find.text('A Shortcut To Step 2'));
        await tester.pumpAndSettle();
        expect(find.text('Flow A Step 2 (via_parser:true)'), findsOneWidget);
        expect(identical(flowAStep2Nearest, subContainerA), isTrue);

        // 返回子 Navigator 第一页，再关闭 /flow_a
        await tester.tap(find.text('Pop Step 2'));
        await tester.pumpAndSettle();
        expect(find.text('Flow A Step 1'), findsOneWidget);

        await tester.tap(find.text('Close Flow A'));
        await tester.pumpAndSettle();
        expect(find.text('App Home'), findsOneWidget);

        // 进入 /flow_b（另一个子容器 sub_flow_b）
        await tester.tap(find.text('Go Flow B'));
        await tester.pumpAndSettle();
        expect(find.text('Flow B Home'), findsOneWidget);
        expect(subBExecCount, equals(1));
        expect(identical(flowBNearest, subContainerB), isTrue);
        expect(identical(flowBApp, Module.app), isTrue);

        await tester.tap(find.text('Close Flow B'));
        await tester.pumpAndSettle();
        expect(find.text('App Home'), findsOneWidget);

        // 重新进入 /flow_a，子容器重新执行 initializerExecutor，而 core/app 始终只执行一次
        await tester.tap(find.text('Go Flow A'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Flow A Loading'), findsOneWidget);
        expect(subAExecCount, equals(3));

        subACompleters[2].complete();
        await tester.pumpAndSettle();
        expect(find.text('Flow A Step 1'), findsOneWidget);

        expect(coreExecCount, equals(1));
        expect(appExecCount, equals(1));
      },
    );

    /// 同一子容器在两个不同页面同时打开时，一个页面的嵌套初始化失败/重试不影响另一个页面
    testWidgets(
      'shared sub-container failure in one page does not affect another page',
      (tester) async {
        var execCount = 0;
        MIController? failedController;

        Module.registerModule(
          containerId: 'sub_flow_shared_err',
          module: Module(
            name: 'shared_err_mod',
            isIntraModule: true,
            initializerExecutor: (_) async {
              execCount++;
              if (execCount == 2) {
                throw StateError('alt page init failed');
              }
            },
            initializerErrorBuilder: (context, error, attempt, controller) {
              failedController = controller;
              return Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('SubError: $error'),
                      ElevatedButton(
                        onPressed: () => controller.retry(),
                        child: const Text('Retry Sub'),
                      ),
                    ],
                  ),
                ),
              );
            },
            pages: {
              '/page_1': (_) => Builder(
                    builder: (context) => Scaffold(
                      body: Column(
                        children: [
                          const Text('Shared Page 1'),
                          ElevatedButton(
                            onPressed: () =>
                                Navigator.of(context, rootNavigator: true)
                                    .pushNamed('/shared_host_2'),
                            child: const Text('Open Shared Host 2'),
                          ),
                        ],
                      ),
                    ),
                  ),
              '/page_2': (_) => const Scaffold(
                    body: Text('Shared Page 2'),
                  ),
            },
          ),
        );
        final sharedSub = Module.getModuleContainer('sub_flow_shared_err')!;

        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            initialRoute: '/',
            routes: {
              '/': (_) => _NestedContainerPage(
                    container: sharedSub,
                    loadingLabel: 'Loading Host 1',
                    initialRoute: '/page_1',
                  ),
              '/shared_host_2': (_) => _NestedContainerPage(
                    container: sharedSub,
                    loadingLabel: 'Loading Host 2',
                    initialRoute: '/page_2',
                  ),
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Shared Page 1'), findsOneWidget);
        expect(execCount, equals(1));

        // 第二个页面（复用同一子容器）初始化失败
        await tester.tap(find.text('Open Shared Host 2'));
        await tester.pumpAndSettle();
        expect(find.textContaining('SubError:'), findsOneWidget);
        expect(failedController, isNotNull);

        // 第一个页面仍正常存活（offstage 存在于路由栈中，未被重置为错误状态）
        expect(find.text('Shared Page 1', skipOffstage: false), findsOneWidget);

        // 在第二个页面重试后恢复正常
        await tester.tap(find.text('Retry Sub'));
        await tester.pumpAndSettle();
        expect(execCount, equals(3));
        expect(find.text('Shared Page 2'), findsOneWidget);
      },
    );
  });
}

class _NestedContainerPage extends StatelessWidget {
  final ModuleContainer container;
  final String loadingLabel;
  final String initialRoute;
  final Object? routeArguments;

  const _NestedContainerPage({
    required this.container,
    required this.loadingLabel,
    required this.initialRoute,
    this.routeArguments,
  });

  @override
  Widget build(BuildContext context) {
    return ModuleContainerInitializer(
      moduleContainer: container,
      loading: Scaffold(
        body: Center(child: Text(loadingLabel)),
      ),
      child: Navigator(
        initialRoute: initialRoute,
        onGenerateInitialRoutes: (navigator, initialRouteName) {
          final route = container.generateRouteFactory(
            RouteSettings(name: initialRouteName, arguments: routeArguments),
          );
          if (route != null) return [route];
          return [];
        },
        onGenerateRoute: container.generateRouteFactory,
      ),
    );
  }
}
