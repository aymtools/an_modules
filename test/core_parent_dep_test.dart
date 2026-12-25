import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// core 具有特殊性：即使不通过 _ModuleContainerScope 暴露，子容器依赖 core 模块也不应报错
  testWidgets(
      'child container depending on core module succeeds without core in ancestor scope',
      (tester) async {
    const childId = 'gb_child_core_dep';
    final order = <String>[];

    Module.registerModule(
      containerId: kCoreContainerId,
      module: Module(
        name: 'gb_core_shared_dep',
        initializerExecutor: (_) {
          order.add('core');
        },
      ),
    );
    Module.registerModule(
      containerId: childId,
      module: Module(
        name: 'gb_child_after_core',
        requiredDependencies: const ['gb_core_shared_dep'],
        initializerExecutor: (_) {
          order.add('child');
        },
      ),
    );

    final child = Module.getModuleContainer(childId)!;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ModuleContainerInitializer(
          moduleContainer: child,
          loading: const Text('Loading'),
          child: const Text('Child Done'),
        ),
      ),
    );

    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(order, ['core', 'child']);
    expect(find.text('Child Done'), findsOneWidget);
  });
}
