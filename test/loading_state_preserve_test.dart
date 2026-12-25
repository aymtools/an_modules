import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _StatefulLoading extends StatefulWidget {
  final String id;
  final VoidCallback onInitState;

  const _StatefulLoading({
    required this.id,
    required this.onInitState,
  });

  @override
  State<_StatefulLoading> createState() => _StatefulLoadingState();
}

class _StatefulLoadingState extends State<_StatefulLoading> {
  @override
  void initState() {
    super.initState();
    widget.onInitState();
  }

  @override
  Widget build(BuildContext context) {
    return Text('Loading:${widget.id}');
  }
}

void main() {
  /// #7: _core -> container 过渡期间保持 loading Widget State 不重置，且并发挂载无 GlobalKey 冲突
  testWidgets(
      'preserves loading state across core-to-container transition without GlobalKey conflicts',
      (tester) async {
    final coreCompleter = Completer<void>();
    final containerCompleter = Completer<void>();
    var coreCompleted = false;

    const containerId = 'gb_loading_preserve';

    Module.registerModule(
      containerId: kCoreContainerId,
      module: Module(
        name: 'gb_loading_core_mod',
        initializerExecutor: (_) {
          if (coreCompleted) return null;
          return coreCompleter.future;
        },
      ),
    );
    Module.registerModule(
      containerId: containerId,
      module: Module(
        name: 'gb_loading_container_mod',
        initializerExecutor: (_) => containerCompleter.future,
      ),
    );

    final container = Module.getModuleContainer(containerId)!;
    var initCountA = 0;
    var initCountB = 0;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            ModuleContainerInitializer(
              moduleContainer: container,
              loading: _StatefulLoading(
                id: 'A',
                onInitState: () => initCountA++,
              ),
              child: const Text('Done:A'),
            ),
            ModuleContainerInitializer(
              moduleContainer: container,
              loading: _StatefulLoading(
                id: 'B',
                onInitState: () => initCountB++,
              ),
              child: const Text('Done:B'),
            ),
          ],
        ),
      ),
    );

    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(initCountA, 1);
    expect(initCountB, 1);
    expect(find.text('Loading:A'), findsOneWidget);
    expect(find.text('Loading:B'), findsOneWidget);

    // _core 完成，切换到 container 的 loading 阶段，State 必须保持不重建
    coreCompleted = true;
    coreCompleter.complete();
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(initCountA, 1);
    expect(initCountB, 1);
    expect(find.text('Loading:A'), findsOneWidget);
    expect(find.text('Loading:B'), findsOneWidget);

    containerCompleter.complete();
    await tester.pumpAndSettle();

    expect(find.text('Done:A'), findsOneWidget);
    expect(find.text('Done:B'), findsOneWidget);
  });
}
