import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// #2: 异步 core 未完成时，parent.loading 内嵌依赖 parent 的子容器不应误报父容器未挂载
  testWidgets(
      'child inside parent.loading waits for async core then parent dependency',
      (tester) async {
    final coreCompleter = Completer<void>();
    final parentDepCompleter = Completer<void>();
    final parentTailCompleter = Completer<void>();
    var coreCompleted = false;
    var childExecuted = false;

    const parentId = 'gb_async_core_parent';
    const childId = 'gb_async_core_child';

    Module.registerModule(
      containerId: kCoreContainerId,
      module: Module(
        name: 'gb_async_core_mod',
        initializerExecutor: (_) {
          if (coreCompleted) return null;
          return coreCompleter.future;
        },
      ),
    );
    Module.registerModule(
      containerId: parentId,
      module: Module(
        name: 'gb_async_parent_dep',
        initializerExecutor: (_) => parentDepCompleter.future,
      ),
    );
    Module.registerModule(
      containerId: parentId,
      module: Module(
        name: 'gb_async_parent_tail',
        initializerExecutor: (_) => parentTailCompleter.future,
      ),
    );
    Module.registerModule(
      containerId: childId,
      module: Module(
        name: 'gb_async_child_mod',
        requiredDependencies: const ['gb_async_parent_dep'],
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
    expect(tester.takeException(), isNull);
    expect(childExecuted, isFalse);
    expect(find.text('Child Loading'), findsOneWidget);

    // 完成 core：parent 进入初始化，child 仍需等待 parent_dep
    coreCompleted = true;
    coreCompleter.complete();
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(childExecuted, isFalse);
    expect(find.text('Child Loading'), findsOneWidget);

    // 完成 parent_dep（parent_tail 仍未完成，保持 parent 处于 loading）
    parentDepCompleter.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(childExecuted, isTrue);
    expect(find.text('Child Done'), findsOneWidget);

    parentTailCompleter.complete();
    await tester.pumpAndSettle();
    expect(find.text('Parent Done'), findsOneWidget);
  });
}
