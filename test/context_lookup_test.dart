import 'dart:async';

import 'package:an_modules/an_modules.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BuildContext ModuleContainer Lookup', () {
    /// 嵌套容器时能正确获取最近的容器，并可按名称向上查找到外层容器
    testWidgets('finds nearest container and ancestor container by name',
        (tester) async {
      const outerId = 'ctx_outer';
      const innerId = 'ctx_inner';
      const siblingId = 'ctx_sibling';

      Module.registerModule(
        containerId: outerId,
        module: Module(name: 'outer_mod'),
      );
      Module.registerModule(
        containerId: innerId,
        module: Module(name: 'inner_mod'),
      );
      Module.registerModule(
        containerId: siblingId,
        module: Module(name: 'sibling_mod'),
      );

      final outer = Module.getModuleContainer(outerId)!;
      final inner = Module.getModuleContainer(innerId)!;

      ModuleContainer? nearestFromInner;
      ModuleContainer? foundOuterFromInner;
      ModuleContainer? foundInnerFromInner;
      ModuleContainer? foundSiblingFromInner;
      ModuleContainer? foundEmptyFromInner;
      ModuleContainer? nearestFromOuter;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: outer,
            loading: const Text('Outer Loading'),
            child: Builder(
              builder: (outerCtx) {
                nearestFromOuter = outerCtx.findModuleContainer();
                return ModuleContainerInitializer(
                  moduleContainer: inner,
                  loading: const Text('Inner Loading'),
                  child: Builder(
                    builder: (innerCtx) {
                      nearestFromInner = innerCtx.findModuleContainer();
                      foundOuterFromInner =
                          innerCtx.findModuleContainer(outerId);
                      foundInnerFromInner =
                          innerCtx.findModuleContainer(innerId);
                      foundSiblingFromInner =
                          innerCtx.findModuleContainer(siblingId);
                      foundEmptyFromInner = innerCtx.findModuleContainer('');
                      return const Text('Ready');
                    },
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(identical(nearestFromOuter, outer), isTrue);
      expect(identical(nearestFromInner, inner), isTrue);
      expect(identical(foundOuterFromInner, outer), isTrue);
      expect(identical(foundInnerFromInner, inner), isTrue);
      expect(foundSiblingFromInner, isNull);
      expect(foundEmptyFromInner, isNull);
    });

    /// 在 loading 阶段也能通过 context 获取到所属容器
    testWidgets('finds container during loading phase', (tester) async {
      const containerId = 'ctx_loading_phase';
      final pending = Completer<void>();

      Module.registerModule(
        containerId: containerId,
        module: Module(
          name: 'loading_phase_mod',
          initializerExecutor: (_) => pending.future,
        ),
      );
      final container = Module.getModuleContainer(containerId)!;

      ModuleContainer? foundInLoading;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ModuleContainerInitializer(
            moduleContainer: container,
            loading: Builder(
              builder: (ctx) {
                foundInLoading = ctx.findModuleContainer();
                return const Text('Loading');
              },
            ),
            child: const Text('Ready'),
          ),
        ),
      );

      expect(identical(foundInLoading, container), isTrue);

      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Ready'), findsOneWidget);
    });

    /// 不存在祖先容器时 findModuleContainer 返回 null，getModuleContainer 抛出 StateError
    testWidgets('returns null or throws StateError when container not found',
        (tester) async {
      ModuleContainer? found;
      Object? nearestError;
      Object? namedError;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (ctx) {
              found = ctx.findModuleContainer();
              try {
                ctx.getModuleContainer();
              } catch (e) {
                nearestError = e;
              }
              try {
                ctx.getModuleContainer('missing_id');
              } catch (e) {
                namedError = e;
              }
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(found, isNull);
      expect(nearestError, isA<StateError>());
      expect(namedError, isA<StateError>());
    });
  });
}
