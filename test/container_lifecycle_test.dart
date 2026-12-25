import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Container Lifecycle & Nested Routes', () {
    /// 销毁后重新挂载应重新执行 initializerExecutor，并使用新的 loading Widget
    testWidgets('re-executes initializerExecutor on remount with new loading',
        (tester) async {
      const containerId = 'lifecycle_remount';
      var execCount = 0;
      Completer<void>? pending;

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'remount_mod',
          initializerExecutor: (attempt) async {
            execCount++;
            // 确保可以读取到有效的 BuildContext
            expect(attempt.context.mounted, isTrue);
            pending = Completer<void>();
            await pending!.future;
          },
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      // 首次挂载
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading 1'),
            child: const Text('Ready 1'),
          ),
        ),
      );
      expect(find.text('Loading 1'), findsOneWidget);
      expect(execCount, equals(1));

      pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ready 1'), findsOneWidget);

      // 卸载容器 UI
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox.shrink(),
        ),
      );

      // 重新挂载：必须重新执行 initializerExecutor 且渲染新的 loading
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading 2'),
            child: const Text('Ready 2'),
          ),
        ),
      );
      expect(find.text('Loading 2'), findsOneWidget);
      expect(execCount, equals(2));

      pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ready 2'), findsOneWidget);
    });

    /// 初始化未完成时卸载并重建，旧的异步回调/异常不应污染新会话
    testWidgets('ignores stale async completion and error after remount',
        (tester) async {
      const containerId = 'lifecycle_stale_async';
      var execCount = 0;
      final firstCompleter = Completer<void>();
      final secondCompleter = Completer<void>();

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'stale_mod',
          initializerExecutor: (attempt) async {
            execCount++;
            if (execCount == 1) {
              await firstCompleter.future;
            } else {
              await secondCompleter.future;
            }
          },
          initializerErrorBuilder: (context, error, attempt, controller) =>
              Text('Error: $error'),
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      // 首次挂载（保持在 loading）
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading 1'),
            child: const Text('Ready 1'),
          ),
        ),
      );
      expect(execCount, equals(1));

      // 卸载并重新挂载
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
            moduleContainer: container,
            loading: const Text('Loading 2'),
            child: const Text('Ready 2'),
          ),
        ),
      );
      expect(execCount, equals(2));
      expect(find.text('Loading 2'), findsOneWidget);

      // 旧任务抛错，不应影响新挂载的 loading 状态
      firstCompleter.completeError('stale error');
      await tester.pumpAndSettle();
      expect(find.text('Loading 2'), findsOneWidget);
      expect(find.textContaining('Error:'), findsNothing);

      // 新任务正常完成
      secondCompleter.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ready 2'), findsOneWidget);
    });

    /// 同一容器同时出现在嵌套/并发挂载点时，各自拥有独立执行器与状态，互不干扰
    testWidgets('runs independent initializer runners for concurrent mounts',
        (tester) async {
      const containerId = 'lifecycle_nested';
      var execCount = 0;
      var showSecond = true;
      var showRoot = true;
      final completers = <Completer<void>>[];
      final contexts = <BuildContext>[];

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'nested_mod',
          isIntraModule: true,
          routeParser: (context, settings) {
            if (settings.name == '/alias') {
              return RouteSettings(name: '/target', arguments: context.mounted);
            }
            return null;
          },
          pages: {
            '/target': (args) => Text('Target mounted=$args'),
          },
          initializerExecutor: (attempt) async {
            execCount++;
            contexts.add(attempt.context);
            final completer = Completer<void>();
            completers.add(completer);
            await completer.future;
          },
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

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
                  ModuleContainerInitializer(
                    moduleContainer: container,
                    loading: const Text('Outer Loading'),
                    child: const Text('Outer Ready'),
                  ),
                  if (showSecond)
                    ModuleContainerInitializer(
                      moduleContainer: container,
                      loading: const Text('Inner Loading'),
                      child: const Text('Inner Ready'),
                    ),
                ],
              );
            },
          ),
        ),
      );

      // 两个挂载点同时处于 loading，各自独立执行，无 GlobalKey 冲突
      expect(find.text('Outer Loading'), findsOneWidget);
      expect(find.text('Inner Loading'), findsOneWidget);
      expect(execCount, equals(2));
      expect(identical(contexts[0], contexts[1]), isFalse);

      // 仅完成第一个挂载点，第二个仍保持 loading（状态完全隔离）
      completers[0].complete();
      await tester.pumpAndSettle();
      expect(find.text('Outer Ready'), findsOneWidget);
      expect(find.text('Inner Loading'), findsOneWidget);

      // 第二个挂载点未完成直接销毁，不影响第一个挂载点
      setHostState(() => showSecond = false);
      await tester.pumpAndSettle();
      expect(find.text('Outer Ready'), findsOneWidget);
      expect(find.text('Inner Loading'), findsNothing);

      // 第二个挂载点销毁后，第一个仍持有有效 BuildContext，routeParser 正常工作
      final route = container.generateRouteFactory(
        const RouteSettings(name: '/alias'),
      );
      expect(route, isNotNull);
      expect(route!.settings.name, equals('/target'));
      expect(route.settings.arguments, isTrue);

      // 销毁全部挂载点并重新挂载，两个挂载点都重新执行 initializerExecutor
      setHostState(() {
        showRoot = false;
        showSecond = true;
      });
      await tester.pumpAndSettle();

      setHostState(() => showRoot = true);
      await tester.pumpAndSettle();
      expect(find.text('Outer Loading'), findsOneWidget);
      expect(find.text('Inner Loading'), findsOneWidget);
      expect(execCount, equals(4));

      completers[2].complete();
      completers[3].complete();
      await tester.pumpAndSettle();
      expect(find.text('Outer Ready'), findsOneWidget);
      expect(find.text('Inner Ready'), findsOneWidget);
    });

    /// 一个挂载点失败进入 error 状态，不影响同容器的另一个并发挂载点
    testWidgets('error in one mount does not affect sibling mount',
        (tester) async {
      const containerId = 'lifecycle_isolated_error';
      var execCount = 0;
      MIController? failedController;

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'isolated_error_mod',
          initializerExecutor: (attempt) async {
            execCount++;
            if (execCount == 1) {
              throw StateError('first mount failed');
            }
          },
          initializerErrorBuilder: (context, error, attempt, controller) {
            failedController = controller;
            return Text('MountError: $error');
          },
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              ModuleContainerInitializer(
                moduleContainer: container,
                loading: const Text('Loading A'),
                child: const Text('Ready A'),
              ),
              ModuleContainerInitializer(
                moduleContainer: container,
                loading: const Text('Loading B'),
                child: const Text('Ready B'),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('MountError:'), findsOneWidget);
      expect(find.text('Ready A'), findsNothing);
      expect(find.text('Ready B'), findsOneWidget);

      failedController!.retry();
      await tester.pumpAndSettle();

      expect(execCount, equals(3));
      expect(find.text('Ready A'), findsOneWidget);
      expect(find.text('Ready B'), findsOneWidget);
    });

    /// retry 时应清空 lastError 并能获取有效 BuildContext
    test('MIContext.copyWith clears lastError when explicitly passed null', () {
      final ctx = MIContext(count: 0, lastError: 'boom');
      final unchanged = ctx.copyWith(count: 1);
      expect(unchanged.lastError, equals('boom'));
      expect(unchanged.count, equals(1));

      final cleared = ctx.copyWith(count: 1, lastError: null);
      expect(cleared.lastError, isNull);
      expect(cleared.count, equals(1));
    });

    /// retry 流程中可正确重置 lastError 并拿到有效 context 完成初始化
    testWidgets('retry succeeds with valid context after error', (tester) async {
      const containerId = 'lifecycle_retry';
      var attempts = 0;
      MIController? capturedController;
      Object? secondAttemptError = 'unset';

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'retry_mod',
          initializerExecutor: (attempt) async {
            attempts++;
            expect(attempt.context.mounted, isTrue);
            if (attempts == 1) {
              throw StateError('first failure');
            }
            secondAttemptError = attempt.lastError;
          },
          initializerErrorBuilder: (context, error, attempt, controller) {
            capturedController = controller;
            return Text('Error: $error');
          },
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading'),
            child: const Text('Done'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Error:'), findsOneWidget);
      expect(capturedController, isNotNull);

      capturedController!.retry();
      await tester.pumpAndSettle();

      expect(attempts, equals(2));
      expect(secondAttemptError, isNull);
      expect(find.text('Done'), findsOneWidget);
    });

    /// parentContainerId 首次设置应生效（修复先前判断条件反转的 bug）
    test('parentContainerId can be set to parent container', () {
      const parentId = 'parent_container_fix';
      const childId = 'child_container_fix';

      Module.registerModule(
        containerId: parentId,
        module: Module(name: 'parent_dep'),
      );
      Module.registerModule(
        containerId: childId,
        module: Module(
          name: 'child_mod',
          requiredDependencies: ['parent_dep'],
        ),
      );

      final child = Module.getModuleContainer(childId)!;
      child.parentContainerId = parentId;

      expect(() => child.generateRouters, returnsNormally);
      expect(child.getModulesNames(), equals(['child_mod']));
    });

    /// parentContainerId 校验：禁止空值、自引用、循环引用、初始化后修改及修改 app/core 父容器
    test('parentContainerId rejects invalid, cyclic, initialized, app and core parents',
        () {
      // 空字符串
      Module.registerModule(
        containerId: 'p_empty_check',
        module: Module(name: 'm_empty'),
      );
      final emptyCheck = Module.getModuleContainer('p_empty_check')!;
      expect(() => emptyCheck.parentContainerId = '', throwsA(isA<ArgumentError>()));

      // 自引用
      Module.registerModule(
        containerId: 'p_self_check',
        module: Module(name: 'm_self'),
      );
      final selfCheck = Module.getModuleContainer('p_self_check')!;
      expect(
        () => selfCheck.parentContainerId = 'p_self_check',
        throwsA(isA<StateError>()),
      );

      // 二元/三元容器环：A -> B -> C -> A
      Module.registerModule(
        containerId: 'p_cycle_a',
        module: Module(name: 'm_a'),
      );
      Module.registerModule(
        containerId: 'p_cycle_b',
        module: Module(name: 'm_b'),
      );
      Module.registerModule(
        containerId: 'p_cycle_c',
        module: Module(name: 'm_c'),
      );
      final cycleA = Module.getModuleContainer('p_cycle_a')!;
      final cycleB = Module.getModuleContainer('p_cycle_b')!;
      final cycleC = Module.getModuleContainer('p_cycle_c')!;
      cycleA.parentContainerId = 'p_cycle_b';
      cycleB.parentContainerId = 'p_cycle_c';
      expect(
        () => cycleC.parentContainerId = 'p_cycle_a',
        throwsA(isA<StateError>()),
      );

      // 初始化后禁止修改
      Module.registerModule(
        containerId: 'p_after_init',
        module: Module(name: 'm_after_init'),
      );
      final afterInit = Module.getModuleContainer('p_after_init')!;
      afterInit.generateRouters;
      expect(
        () => afterInit.parentContainerId = kAppContainerId,
        throwsA(isA<StateError>()),
      );

      // app 和 core 禁止修改 parentContainerId
      expect(
        () => Module.app.parentContainerId = 'p_after_init',
        throwsA(isA<StateError>()),
      );
      expect(
        () => Module.getModuleContainer(kCoreContainerId)!.parentContainerId =
            kAppContainerId,
        throwsA(isA<StateError>()),
      );
    });

    /// routeParser 出现循环转换时抛出 StateError 而非死循环
    testWidgets('circular routeParser throws StateError', (tester) async {
      const containerId = 'lifecycle_circular_parser';
      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'parser_mod',
          routeParser: (context, settings) {
            if (settings.name == '/a') return const RouteSettings(name: '/b');
            if (settings.name == '/b') return const RouteSettings(name: '/a');
            return null;
          },
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading'),
            child: const Text('Ready'),
          ),
        ),
      );

      expect(
        () => container.generateRouteFactory(const RouteSettings(name: '/a')),
        throwsA(isA<StateError>()),
      );
    });

    /// 无活跃 BuildContext 时调用含 routeParser 的 generateRouteFactory 抛出清晰 StateError
    test('routeParser without active context throws StateError', () {
      const containerId = 'lifecycle_no_context_parser';
      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'no_ctx_mod',
          routeParser: (context, settings) => null,
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      expect(
        () => container.generateRouteFactory(const RouteSettings(name: '/x')),
        throwsA(isA<StateError>()),
      );
    });

    /// onceInitializer 抛错后重试应再次执行，成功后再重挂载则不再执行
    testWidgets('onceInitializer retries on failure and skips after success',
        (tester) async {
      const containerId = 'lifecycle_once_retry';
      var onceCalls = 0;
      MIController? capturedController;

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'once_retry_mod',
          // ignore: deprecated_member_use_from_same_package
          onceInitializer: (context) {
            onceCalls++;
            if (onceCalls == 1) {
              throw StateError('once failed');
            }
          },
          initializerErrorBuilder: (context, error, attempt, controller) {
            capturedController = controller;
            return Text('OnceError: $error');
          },
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading'),
            child: const Text('OnceDone'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(onceCalls, equals(1));
      expect(find.textContaining('OnceError:'), findsOneWidget);

      capturedController!.retry();
      await tester.pumpAndSettle();
      expect(onceCalls, equals(2));
      expect(find.text('OnceDone'), findsOneWidget);

      // 卸载后重新挂载：已成功的 onceInitializer 不再重复调用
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
            moduleContainer: container,
            loading: const Text('Loading'),
            child: const Text('OnceDone 2'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(onceCalls, equals(2));
      expect(find.text('OnceDone 2'), findsOneWidget);
    });

    /// 大量无 executor 的链式依赖模块可通过迭代调度正常完成
    testWidgets('completes large chain of modules without executor iteratively',
        (tester) async {
      const containerId = 'lifecycle_no_exec_chain';
      const count = 200;
      for (var i = 0; i < count; i++) {
        Module.registerModule(
          containerId: containerId,
          module: Module(
            name: 'chain_$i',
            requiredDependencies: i == 0 ? null : ['chain_${i - 1}'],
          ),
        );
      }
      final container = Module.getModuleContainer(containerId)!;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: const Text('Loading'),
            child: const Text('ChainDone'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ChainDone'), findsOneWidget);
      expect(container.getModulesNames().length, equals(count));
    });
  });
}
