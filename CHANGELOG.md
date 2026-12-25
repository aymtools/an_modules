## 1.5.0

* Decoupled `ModuleContainer` (append-only registration, dependency graph, and route metadata) from per-mount `_ModuleContainerInitRunner`, allowing the same sub-container to mount concurrently across nested `Navigator`s with isolated loading, error, and retry states.
* Enforced singleton semantics for `core` and `app`: `core` initializes once globally (`persistent: true`) even in plain Flutter apps without `AppInitializer`, while `app` recreates its session after all mounts unmount (`persistent: false`).
* Added `BuildContextModuleContainerExt` (`findModuleContainer([containerId])` and `getModuleContainer([containerId])`).
* Added `ModuleContainer.generateRouteFactoryOf(GlobalKey<NavigatorState> navigatorKey)` to dynamically bind `navigatorKey.currentContext` for `routeParser` in nested `Navigator`s (with unmounted `StateError` guards), and cached the `generateRouteFactory` closure.
* Improved `parentContainerId` validation (rejecting empty, self, duplicate, cyclic, initialized, `app`, and `core` changes) with clearer unregistered-parent error messages, and added cross-container parent dependency waiting (throwing `StateError` when required non-`core` parent containers are missing from the ancestor widget tree; `core` exempted and optional dependencies skipped when unmounted).
* Made `ModuleContainer._initialize()` transactional with full rollback on error, added debug checks for duplicate `page`/`route` names across modules in the same container, and deferred `ModuleContainerInitializer` initialization from constructor to `State.initState()`/`didUpdateWidget()` (throwing `ArgumentError` when no container is supplied).
* Preserved `loading` widget `State` across the `core -> container` transition using an instance-local `GlobalKey` without conflicts across concurrent mounts.
* Added `MIContext.lastStackTrace` (cleared on retry and via `copyWith(lastStackTrace: null)`), reset `core` tasks to `MIState.idle` instead of silently succeeding when all mounts unmount before reading `attempt.context`, and fixed `onceInitializer` retry timing.
* Converted `_schedule()` to iterative traversal, optimized `_topologicalSort()` queue dequeue to O(V + E), added `routeParser` circular-redirect and missing-context checks, updated `_ModuleAssetBundle` to extend `CachingAssetBundle`, and marked `Module` as `abstract final class` to prevent external extension/implementation.
* Added `DESIGN.md`, comprehensive Chinese source comments, and expanded tests covering nested navigation, plain-app sub-containers, context lookup, parent dependencies, loading preservation, asset caching, and route generation.

## 1.4.0

* Added `isIntraModule` property to `Module` to skip asset bundle replacement for intra-app modules.
* Fix Material deprecation warnings.
* Improved and modularized unit test suite.
* Updated documentation with recommendations for `an_modules_common` and Mason templates.

## 1.3.2

* Fix Material deprecation warnings.

## 1.3.1

* Fix: Use assets for Flutter resources

## 1.3.0

* Added other customizable configurations within the module.

## 1.2.0

* Allow specifying inter-module dependencies

## 1.1.0

* Delay the initialization timing.

## 1.0.1

* Optimize code.
* Add example.

## 1.0.0

* Package initialization.
