import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// #3: core 执行期间所有挂载被卸载导致 attempt.context 抛出无可用 context 异常时，
  /// 不静默标记为 success，也不进入 waitingUser，退回 idle 等待下次挂载继续
  testWidgets(
      'core resets to idle when all mounts unmount before reading attempt.context and resumes on next mount',
      (tester) async {
    const containerId = 'gb_core_retry_host';
    final firstPause = Completer<void>();
    var callCount = 0;
    var errorBuilderCalled = false;
    BuildContext? capturedCtx;

    Module.registerModule(
      containerId: kCoreContainerId,
      module: Module(
        name: 'gb_core_ctx_retry_mod',
        initializerExecutor: (attempt) async {
          callCount++;
          if (callCount == 1) {
            await firstPause.future;
          }
          // 第一次恢复时所有挂载均已卸载，此处将触发 _NoActiveContextException
          final ctx = attempt.context;
          capturedCtx = ctx;
        },
        initializerErrorBuilder: (context, error, attempt, controller) {
          errorBuilderCalled = true;
          return const Text('Core Error');
        },
      ),
    );
    Module.registerModule(
      containerId: containerId,
      module: Module(name: 'gb_core_retry_host_mod'),
    );

    final host = Module.getModuleContainer(containerId)!;

    // 首次挂载启动 core 初始化
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ModuleContainerInitializer(
          moduleContainer: host,
          loading: const Text('Loading'),
          child: const Text('Done'),
        ),
      ),
    );
    await tester.pump();
    expect(callCount, 1);

    // 卸载所有挂载，随后恢复第一次异步执行
    await tester.pumpWidget(const SizedBox.shrink());
    firstPause.complete();
    await tester.pumpAndSettle();

    expect(errorBuilderCalled, isFalse);
    expect(capturedCtx, isNull);

    // 重新挂载后，core 应从 idle 重新执行并携带新的有效 BuildContext 成功完成
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ModuleContainerInitializer(
          moduleContainer: host,
          loading: const Text('Loading'),
          child: const Text('Done'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(callCount, 2);
    expect(errorBuilderCalled, isFalse);
    expect(capturedCtx, isNotNull);
    expect(capturedCtx!.mounted, isTrue);
    expect(find.text('Done'), findsOneWidget);
  });
}
