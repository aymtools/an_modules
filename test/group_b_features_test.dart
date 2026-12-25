import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Group B Features', () {
    /// #2: 子容器在祖先链上存在父容器 runner 时，须等待父容器对应依赖任务成功后再执行
    testWidgets('child container waits for mounted parent dependency task',
        (tester) async {
      const parentId = 'gb_parent_wait';
      const childId = 'gb_child_wait';

      final parentDepCompleter = Completer<void>();
      final parentTailCompleter = Completer<void>();
      var childExecuted = false;

      Module.registerModule(
        containerId: parentId,
        module: Module(
          name: 'gb_parent_dep',
          initializerExecutor: (_) => parentDepCompleter.future,
        ),
      );
      Module.registerModule(
        containerId: parentId,
        module: Module(
          name: 'gb_parent_tail',
          initializerExecutor: (_) => parentTailCompleter.future,
        ),
      );
      Module.registerModule(
        containerId: childId,
        module: Module(
          name: 'gb_child_mod',
          requiredDependencies: const ['gb_parent_dep'],
          initializerExecutor: (_) {
            childExecuted = true;
          },
        ),
      );

      final parent = Module.getModuleContainer(parentId)!;
      final child = Module.getModuleContainer(childId)!;
      child.parentContainerId = parentId;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: parent,
            loading: ModuleContainerInitializer(
              moduleContainer: child,
              loading: const Text('Child Loading'),
              child: const Text('Child Done'),
            ),
            child: const Text('Parent Done'),
          ),
        ),
      );

      await tester.pump();
      expect(childExecuted, isFalse);
      expect(find.text('Child Loading'), findsOneWidget);

      // 完成父容器被依赖任务，但保留父容器仍在 loading 中以便观察子容器继续执行
      parentDepCompleter.complete();
      await tester.pumpAndSettle();
      expect(childExecuted, isTrue);
      expect(find.text('Child Done'), findsOneWidget);

      // 清理剩余 Future
      parentTailCompleter.complete();
      await tester.pumpAndSettle();
      expect(find.text('Parent Done'), findsOneWidget);
    });

    /// #2: 非 core 父容器未挂载在祖先树中时应报错，且不应触发父容器或子容器模块执行
    testWidgets('throws StateError when non-core parent container is not mounted',
        (tester) async {
      const parentId = 'gb_parent_unmounted';
      const childId = 'gb_child_unmounted';

      var parentExecuted = false;
      var childExecuted = false;

      Module.registerModule(
        containerId: parentId,
        module: Module(
          name: 'gb_unmounted_parent_dep',
          initializerExecutor: (_) {
            parentExecuted = true;
          },
        ),
      );
      Module.registerModule(
        containerId: childId,
        module: Module(
          name: 'gb_unmounted_child_mod',
          requiredDependencies: const ['gb_unmounted_parent_dep'],
          initializerExecutor: (_) {
            childExecuted = true;
          },
        ),
      );

      final child = Module.getModuleContainer(childId)!;
      child.parentContainerId = parentId;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: child,
            loading: const Text('Child Loading'),
            child: const Text('Child Done'),
          ),
        ),
      );

      final exception = tester.takeException();
      expect(exception, isA<StateError>());
      expect(
        exception.toString(),
        contains('Parent container "$parentId"'),
      );
      expect(parentExecuted, isFalse);
      expect(childExecuted, isFalse);
    });

    /// #4: generateRouteFactoryOf(navigatorKey) 动态读取对应 Navigator 的 currentContext，未挂载/卸载后调用抛出 StateError
    testWidgets(
        'generateRouteFactoryOf reads GlobalKey<NavigatorState>.currentContext and guards unmounted',
        (tester) async {
      const containerId = 'gb_route_factory_of';
      final observedLabels = <String>[];

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'gb_route_mod',
          pages: {
            '/target': (_) => const Text('Target Page'),
          },
          routeParser: (context, settings) {
            if (settings.name == '/alias') {
              final label =
                  context.findAncestorWidgetOfExactType<_LabelScope>()?.label ??
                      'none';
              observedLabels.add(label);
              return const RouteSettings(name: '/target');
            }
            return null;
          },
        ),
      );

      final container = Module.getModuleContainer(containerId)!;
      final navKeyA = GlobalKey<NavigatorState>();
      final navKeyB = GlobalKey<NavigatorState>();
      final factoryA = container.generateRouteFactoryOf(navKeyA);
      final factoryB = container.generateRouteFactoryOf(navKeyB);

      // 挂载前 currentContext 为空，调用必须抛 StateError
      expect(
        () => factoryA(const RouteSettings(name: '/alias')),
        throwsA(isA<StateError>()),
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              Expanded(
                child: _LabelScope(
                  label: 'MountA',
                  child: Navigator(
                    key: navKeyA,
                    initialRoute: '/alias',
                    onGenerateRoute: factoryA,
                  ),
                ),
              ),
              Expanded(
                child: _LabelScope(
                  label: 'MountB',
                  child: Navigator(
                    key: navKeyB,
                    initialRoute: '/alias',
                    onGenerateRoute: factoryB,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(find.text('Target Page'), findsNWidgets(2));
      expect(observedLabels, ['MountA', 'MountB']);

      // 卸载后再调用必须抛 StateError
      await tester.pumpWidget(const SizedBox.shrink());
      expect(
        () => factoryA(const RouteSettings(name: '/alias')),
        throwsA(isA<StateError>()),
      );
    });

    /// #8: ModuleContainerInitializer 构造函数不再触发 _initialize()，延后到 State.initState()
    testWidgets('ModuleContainerInitializer defers _initialize until initState',
        (tester) async {
      const containerId = 'gb_deferred_init';
      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'gb_missing_dep_mod',
          requiredDependencies: const ['non_existent_dep'],
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      // 构造阶段不抛出异常
      final widget = ModuleContainerInitializer(
        moduleContainer: container,
        loading: const SizedBox.shrink(),
        child: const SizedBox.shrink(),
      );

      await tester.pumpWidget(widget);
      final exception = tester.takeException();
      expect(exception, isA<StateError>());
      expect(exception.toString(), contains('Missing required dependency'));
    });

    /// #9: MIContext.lastStackTrace 在异常时记录堆栈，retry() 后清空，copyWith 支持显式置空
    testWidgets('MIContext records lastStackTrace on error and clears on retry',
        (tester) async {
      const containerId = 'gb_stacktrace';
      StackTrace? errorStackInBuilder;
      StackTrace? stackSeenOnRetry;
      var shouldThrow = true;

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'gb_err_mod',
          initializerExecutor: (attempt) {
            if (attempt.isRetry) {
              stackSeenOnRetry = attempt.lastStackTrace;
            }
            if (shouldThrow) {
              throw StateError('boom');
            }
          },
          initializerErrorBuilder: (context, error, attempt, controller) {
            errorStackInBuilder = attempt.lastStackTrace;
            return GestureDetector(
              onTap: () {
                shouldThrow = false;
                controller.retry();
              },
              child: const Text('Retry'),
            );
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
      expect(find.text('Retry'), findsOneWidget);
      expect(errorStackInBuilder, isNotNull);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
      expect(stackSeenOnRetry, isNull);

      // 直接验证 copyWith(lastStackTrace: null) 语义
      final original = MIContext(
        count: 0,
        lastError: 'err',
        lastStackTrace: errorStackInBuilder,
      );
      expect(original.copyWith(count: 1).lastStackTrace, errorStackInBuilder);
      expect(original.copyWith(lastStackTrace: null).lastStackTrace, isNull);
    });

    /// #12: generateRouteFactory 返回值被缓存，重复访问返回同一闭包实例
    test('generateRouteFactory is cached across accesses', () {
      const containerId = 'gb_cached_factory';
      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'gb_cached_mod',
          pages: {'/home': (_) => const SizedBox.shrink()},
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      final f1 = container.generateRouteFactory;
      final f2 = container.generateRouteFactory;
      expect(identical(f1, f2), isTrue);
    });

    /// #1: _initialize() 失败时不应将容器永久标为已初始化，补齐依赖后应可正常重试初始化
    test('failed _initialize leaves container uninitialized and retryable', () {
      const containerId = 'gb_init_rollback';
      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'gb_rb_child',
          requiredDependencies: const ['gb_rb_dep'],
          pages: {'/rb': (_) => const SizedBox.shrink()},
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      expect(() => container.generateRouters, throwsA(isA<StateError>()));
      expect(container.getModulesNames(), isEmpty);

      // 因为失败未锁死 _isInitialized，补注册缺失依赖后可再次初始化成功
      Module.registerModule(
        containerId: containerId,
        module: Module(name: 'gb_rb_dep'),
      );
      final routes = container.generateRouters;
      expect(routes.containsKey('/rb'), isTrue);
      expect(container.getModulesNames(), containsAll(['gb_rb_dep', 'gb_rb_child']));
    });

    /// #3: optionalDependencies 引用未挂载的非 core 父容器时应跳过，不报错且允许子容器执行
    testWidgets(
        'optionalDependencies on unmounted non-core parent does not throw',
        (tester) async {
      const parentId = 'gb_opt_parent_unmounted';
      const childId = 'gb_opt_child_unmounted';
      var parentExecuted = false;
      var childExecuted = false;

      Module.registerModule(
        containerId: parentId,
        module: Module(
          name: 'gb_opt_parent_mod',
          initializerExecutor: (_) {
            parentExecuted = true;
          },
        ),
      );
      Module.registerModule(
        containerId: childId,
        module: Module(
          name: 'gb_opt_child_mod',
          optionalDependencies: const ['gb_opt_parent_mod'],
          initializerExecutor: (_) {
            childExecuted = true;
          },
        ),
      );

      final child = Module.getModuleContainer(childId)!;
      child.parentContainerId = parentId;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: child,
            loading: const Text('Child Loading'),
            child: const Text('Child Done'),
          ),
        ),
      );

      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(parentExecuted, isFalse);
      expect(childExecuted, isTrue);
      expect(find.text('Child Done'), findsOneWidget);
    });

    /// #5: 同容器内不同模块注册同名 page 或 route 时在 debug 模式下抛 StateError，并回滚初始化状态
    test('duplicate page or route across modules throws StateError and rolls back',
        () {
      const dupPageContainerId = 'gb_dup_page';
      Module.registerModule(
        containerId: dupPageContainerId,
        module: Module(
          name: 'gb_dup_p1',
          pages: {'/same': (_) => const SizedBox.shrink()},
        ),
      );
      Module.registerModule(
        containerId: dupPageContainerId,
        module: Module(
          name: 'gb_dup_p2',
          pages: {'/same': (_) => const SizedBox.shrink()},
        ),
      );
      final dupPageContainer = Module.getModuleContainer(dupPageContainerId)!;
      expect(() => dupPageContainer.generateRouters, throwsA(isA<StateError>()));
      expect(dupPageContainer.getModulesNames(), isEmpty);

      const dupRouteContainerId = 'gb_dup_route';
      Module.registerModule(
        containerId: dupRouteContainerId,
        module: Module(
          name: 'gb_dup_r1',
          routes: {
            '/same_route': (_, child) => MaterialPageRoute(
                  settings: const RouteSettings(name: '/same_route'),
                  builder: (_) => child,
                ),
          },
        ),
      );
      Module.registerModule(
        containerId: dupRouteContainerId,
        module: Module(
          name: 'gb_dup_r2',
          routes: {
            '/same_route': (_, child) => MaterialPageRoute(
                  settings: const RouteSettings(name: '/same_route'),
                  builder: (_) => child,
                ),
          },
        ),
      );
      final dupRouteContainer = Module.getModuleContainer(dupRouteContainerId)!;
      expect(
        () => dupRouteContainer.generateRouters,
        throwsA(isA<StateError>()),
      );
      expect(dupRouteContainer.getModulesNames(), isEmpty);
    });

    /// #6: parentContainerId 重复设置统一抛出 StateError
    test('parentContainerId throws StateError when set multiple times', () {
      const containerId = 'gb_parent_repeat';
      Module.registerModule(
        containerId: containerId,
        module: Module(name: 'gb_repeat_mod'),
      );
      final container = Module.getModuleContainer(containerId)!;
      container.parentContainerId = kAppContainerId;
      expect(
        () => container.parentContainerId = 'other_parent',
        throwsA(isA<StateError>()),
      );
    });

    /// #7: parentContainerId 指向未注册父容器时，缺失依赖错误需包含父容器提示
    test('missing dependency message reports unregistered parent container', () {
      const containerId = 'gb_missing_parent_reg';
      const typoParentId = 'gb_non_existent_parent';
      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'gb_mp_mod',
          requiredDependencies: const ['gb_mp_dep'],
        ),
      );
      final container = Module.getModuleContainer(containerId)!;
      container.parentContainerId = typoParentId;

      expect(
        () => container.generateRouters,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('parent container "$typoParentId" is not registered'),
          ),
        ),
      );
    });

    /// #8: ModuleContainerInitializer 缺少容器参数时抛出 ArgumentError
    test('ModuleContainerInitializer throws ArgumentError when container is null',
        () {
      expect(
        () => ModuleContainerInitializer(
          loading: const SizedBox.shrink(),
          child: const SizedBox.shrink(),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}

class _LabelScope extends InheritedWidget {
  final String label;

  const _LabelScope({
    required this.label,
    required super.child,
  });

  @override
  bool updateShouldNotify(covariant _LabelScope oldWidget) =>
      oldWidget.label != label;
}
