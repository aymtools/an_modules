import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Singleton Containers (core & app)', () {
    /// deprecated factory 仍应返回全局唯一的 core 和 app 容器实例
    test('core and app containers are strictly singletons', () {
      // ignore: deprecated_member_use_from_same_package
      final appFromFactory = ModuleContainer(id: kAppContainerId);
      // ignore: deprecated_member_use_from_same_package
      final coreFromFactory = ModuleContainer(id: kCoreContainerId);

      expect(identical(appFromFactory, Module.app), isTrue);
      expect(
        identical(coreFromFactory, Module.getModuleContainer(kCoreContainerId)),
        isTrue,
      );
    });

    /// core 全局永远只初始化一次；app 并发挂载共享单次会话，全部卸载后再次挂载可重新执行
    testWidgets('core executes once globally while app session is unique per lifecycle',
        (tester) async {
      var coreExecCount = 0;
      var appExecCount = 0;
      Completer<void> coreCompleter = Completer<void>();
      Completer<void> appCompleter = Completer<void>();

      Module.registerModule(
        containerId: kCoreContainerId,
        module: Module(
          name: 'singleton_core_mod',
          initializerExecutor: (attempt) async {
            coreExecCount++;
            expect(attempt.context.mounted, isTrue);
            await coreCompleter.future;
          },
        ),
      );

      Module.registerModule(
        containerId: kAppContainerId,
        module: Module(
          name: 'singleton_app_mod',
          initializerExecutor: (attempt) async {
            appExecCount++;
            expect(attempt.context.mounted, isTrue);
            await appCompleter.future;
          },
        ),
      );

      var showSecond = true;
      var showRoot = true;
      late StateSetter setHostState;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) {
              setHostState = setState;
              if (!showRoot) return const SizedBox.shrink();
              return Column(
                children: [
                  AppInitializer(
                    loading: const Text('App Loading 1'),
                    child: const Text('App Ready 1'),
                  ),
                  if (showSecond)
                    AppInitializer(
                      loading: const Text('App Loading 2'),
                      child: const Text('App Ready 2'),
                    ),
                ],
              );
            },
          ),
        ),
      );

      // 两个并发挂载共享同一个 core 会话，只执行一次
      expect(coreExecCount, equals(1));
      expect(appExecCount, equals(0));
      expect(find.text('App Loading 1'), findsOneWidget);
      expect(find.text('App Loading 2'), findsOneWidget);

      // core 完成后，两个并发挂载共享同一个 app 会话，只执行一次
      coreCompleter.complete();
      await tester.pumpAndSettle();
      expect(coreExecCount, equals(1));
      expect(appExecCount, equals(1));

      // app 完成后两个挂载点同时就绪
      appCompleter.complete();
      await tester.pumpAndSettle();
      expect(find.text('App Ready 1'), findsOneWidget);
      expect(find.text('App Ready 2'), findsOneWidget);

      // 仅卸载第二个挂载点，不影响第一个
      setHostState(() => showSecond = false);
      await tester.pumpAndSettle();
      expect(find.text('App Ready 1'), findsOneWidget);
      expect(find.text('App Ready 2'), findsNothing);

      // 全部卸载后再次挂载：core 全局仅执行一次，app 创建新会话重新执行
      setHostState(() {
        showRoot = false;
        showSecond = true;
      });
      await tester.pumpAndSettle();

      appCompleter = Completer<void>();
      setHostState(() => showRoot = true);
      await tester.pumpAndSettle();

      expect(coreExecCount, equals(1));
      expect(appExecCount, equals(2));

      appCompleter.complete();
      await tester.pumpAndSettle();
      expect(find.text('App Ready 1'), findsOneWidget);
      expect(find.text('App Ready 2'), findsOneWidget);

      // 即使直接销毁并重新挂载 core 的 ModuleContainerInitializer，core 仍不会重复初始化
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox.shrink(),
        ),
      );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: Module.getModuleContainer(kCoreContainerId)!,
            loading: const Text('Core Loading'),
            child: const Text('Core Ready'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Core Ready'), findsOneWidget);
      expect(coreExecCount, equals(1));
    });
  });
}
