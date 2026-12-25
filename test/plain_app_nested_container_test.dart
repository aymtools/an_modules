import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Plain Flutter App with Nested Module Container', () {
    /// 普通 Flutter App（不使用 AppInitializer / Module.app）：
    /// 其中某个页面内嵌一个使用模块容器的 Navigator，并多次进入与退出。
    /// 必须保证：core 被执行且全程仅执行一次；模块容器每次进入都会正常重新初始化。
    testWidgets(
      'core executes once while module container re-initializes on every entry',
      (tester) async {
        var coreExecCount = 0;
        var moduleExecCount = 0;
        final coreCompleter = Completer<void>();
        final moduleCompleters = <Completer<void>>[];

        ModuleContainer? nearestInModule;
        ModuleContainer? appInModule;

        // 1. 注册 core 模块
        Module.registerModule(
          containerId: kCoreContainerId,
          module: Module(
            name: 'plain_app_core_mod',
            initializerExecutor: (attempt) async {
              coreExecCount++;
              expect(attempt.context.mounted, isTrue);
              await coreCompleter.future;
            },
          ),
        );

        // 2. 注册独立业务模块容器（不依赖 app 容器）
        Module.registerModule(
          containerId: 'plain_feature_container',
          module: Module(
            name: 'plain_feature_mod',
            isIntraModule: true,
            initializerExecutor: (attempt) async {
              moduleExecCount++;
              expect(attempt.context.mounted, isTrue);
              final completer = Completer<void>();
              moduleCompleters.add(completer);
              await completer.future;
            },
            pages: {
              '/m_home': (_) => Builder(
                    builder: (context) {
                      nearestInModule = context.findModuleContainer();
                      appInModule =
                          context.findModuleContainer(kAppContainerId);
                      return Scaffold(
                        body: Column(
                          children: [
                            Text('Module Home #$moduleExecCount'),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context).pushNamed('/m_detail'),
                              child: const Text('Go Module Detail'),
                            ),
                            ElevatedButton(
                              onPressed: () =>
                                  Navigator.of(context, rootNavigator: true)
                                      .pop(),
                              child: const Text('Exit Module'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              '/m_detail': (_) => Builder(
                    builder: (context) => Scaffold(
                      body: Column(
                        children: [
                          const Text('Module Detail'),
                          ElevatedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text('Back To Module Home'),
                          ),
                        ],
                      ),
                    ),
                  ),
            },
          ),
        );
        final featureContainer =
            Module.getModuleContainer('plain_feature_container')!;

        // 3. 启动普通 MaterialApp（不使用 AppInitializer / Module.app）
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    const Text('Plain Host Home'),
                    ElevatedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ModuleContainerInitializer(
                            moduleContainer: featureContainer,
                            loading: const Scaffold(
                              body: Center(child: Text('Module Loading')),
                            ),
                            child: Navigator(
                              initialRoute: '/m_home',
                              onGenerateRoute:
                                  featureContainer.generateRouteFactory,
                            ),
                          ),
                        ),
                      ),
                      child: const Text('Enter Module'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 首页时既未进入模块，core 也尚未执行
        expect(find.text('Plain Host Home'), findsOneWidget);
        expect(coreExecCount, equals(0));
        expect(moduleExecCount, equals(0));

        // 第 1 次进入模块页：先执行 core（1 次），再执行模块初始化（第 1 次）
        await tester.tap(find.text('Enter Module'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Module Loading'), findsOneWidget);
        expect(coreExecCount, equals(1));
        expect(moduleExecCount, equals(0));

        coreCompleter.complete();
        await tester.pumpAndSettle();
        expect(coreExecCount, equals(1));
        expect(moduleExecCount, equals(1));
        expect(find.text('Module Loading'), findsOneWidget);

        moduleCompleters[0].complete();
        await tester.pumpAndSettle();
        expect(find.text('Module Home #1'), findsOneWidget);
        expect(identical(nearestInModule, featureContainer), isTrue);
        expect(appInModule, isNull);

        // 模块内嵌套 Navigator 跳转与返回
        await tester.tap(find.text('Go Module Detail'));
        await tester.pumpAndSettle();
        expect(find.text('Module Detail'), findsOneWidget);

        await tester.tap(find.text('Back To Module Home'));
        await tester.pumpAndSettle();
        expect(find.text('Module Home #1'), findsOneWidget);

        // 退出模块页回到普通首页
        await tester.tap(find.text('Exit Module'));
        await tester.pumpAndSettle();
        expect(find.text('Plain Host Home'), findsOneWidget);

        // 第 2 次进入模块页：core 不再重复执行（仍为 1），模块重新初始化（第 2 次）
        await tester.tap(find.text('Enter Module'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Module Loading'), findsOneWidget);
        expect(coreExecCount, equals(1));
        expect(moduleExecCount, equals(2));

        moduleCompleters[1].complete();
        await tester.pumpAndSettle();
        expect(find.text('Module Home #2'), findsOneWidget);

        // 再次退出
        await tester.tap(find.text('Exit Module'));
        await tester.pumpAndSettle();
        expect(find.text('Plain Host Home'), findsOneWidget);

        // 第 3 次进入模块页：core 依然为 1，模块第 3 次初始化
        await tester.tap(find.text('Enter Module'));
        await tester.pump();
        await tester.pump();
        expect(find.text('Module Loading'), findsOneWidget);
        expect(coreExecCount, equals(1));
        expect(moduleExecCount, equals(3));

        moduleCompleters[2].complete();
        await tester.pumpAndSettle();
        expect(find.text('Module Home #3'), findsOneWidget);

        expect(coreExecCount, equals(1));
        expect(moduleExecCount, equals(3));
      },
    );
  });
}
