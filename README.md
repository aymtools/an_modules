# an_modules

[![pub package](https://img.shields.io/pub/v/an_modules.svg)](https://pub.dev/packages/an_modules)

A toolkit for Flutter designed for business-functionality-oriented modularization. It provides modular registration, automatic dependency resolution, asynchronous initialization, unified routing management, and multi-container nested navigation support.

> 💡 **Recommendation:**
> - It is recommended to use [`an_modules_common`](https://pub.dev/packages/an_modules_common) for common modular utilities and base components.
> - You can also quickly generate modular code using [Mason](https://pub.dev/packages/mason_cli) with the `an_modules` brick/template.
> - For detailed internal architecture, state machines, and lifecycle guarantees, see [DESIGN.md](DESIGN.md).

---

## ✨ Features

- **📦 Module Declaration & Registration**: Define pages, routes, initializers, and dependencies declaratively using `Module`.
- **🔀 Dependency Resolution & Cycle Detection**: Automatically resolves required dependencies (`requiredDependencies`) and optional dependencies (`optionalDependencies`) via $O(V + E)$ topological sorting with intra-container and cross-container circular dependency detection.
- **🚀 Asynchronous Module Initialization**: Execute async tasks sequentially or in parallel based on the dependency graph (`initializerExecutor`), complete with customizable error retry, stack trace reporting (`MIContext.lastStackTrace`), and UI fallback mechanisms (`initializerErrorBuilder`).
- **🗺️ Unified Route Management**: Seamlessly integrates with `MaterialApp.onGenerateRoute` and nested `Navigator`s (`generateRouteFactory` / `generateRouteFactoryOf(navigatorKey)`), supporting module-scoped page wrappers (`pageWrapper`), custom `PageRoute` builders (`routes`), and route parsers (`routeParser`) with cycle detection.
- **🖼️ Module Asset Isolation**: Automatically scopes `assets/` bundles for non-intra modules (`packages/packageName/assets/...`) using `CachingAssetBundle`, with automatic fallback to the host bundle.
- **🏛️ Multi-Container Architecture**: Supports hierarchical isolation and management of modules using `ModuleContainer` (`core`, `app`, and custom sub-containers). Each mount of a regular sub-container owns an independent initialization runner, while `core` initializes once globally.

---

## 📦 Installation

Add `an_modules` to your `pubspec.yaml`:

```yaml
dependencies:
  an_modules: ^1.5.0
```

Then run:

```bash
flutter pub get
```

---

## 🚀 Quick Start

### 1. Define and Register Modules

Define a `Module` within your feature module:

```dart
import 'package:an_modules/an_modules.dart';
import 'package:flutter/material.dart';

void registerUserModule() {
  Module.registerModule(
    module: Module(
      name: 'user_module',
      requiredDependencies: ['common_module'], // Explicit dependencies
      pages: {
        '/user/profile': (arguments) => const UserProfilePage(),
        '/user/settings': (arguments) => const UserSettingsPage(),
      },
      // Asynchronous module initialization logic
      initializerExecutor: (attempt) async {
        // Perform async setup (e.g., SDK initialization, local storage warming)
        await UserSDK.init();
      },
      // Error handler and retry UI callback
      initializerErrorBuilder: (context, error, attempt, controller) {
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('User module failed to initialize: $error'),
                if (attempt.lastStackTrace != null)
                  Text('${attempt.lastStackTrace}'),
                ElevatedButton(
                  onPressed: () => controller.retry(),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
```

### 2. Integrate with `MaterialApp`

Delegate route generation and initialization to `an_modules` in `MaterialApp`:

```dart
import 'package:an_modules/an_modules.dart';
import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Register all business modules
  registerCommonModule();
  registerUserModule();

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'an_modules Demo',
      initialRoute: '/',
      // 1. Delegate route generation to an_modules (cached closure)
      onGenerateRoute: Module.app.generateRouteFactory,
      // 2. Wrap app with AppInitializer for automatic module initialization
      builder: AppInitializer.builder(
        initializing: const AppInitializingPage(),
      ),
    );
  }
}

class AppInitializingPage extends StatelessWidget {
  const AppInitializingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}
```

### 3. Nested Containers & `GlobalKey<NavigatorState>`

Sub-containers can be mounted independently inside a page (even inside a plain Flutter app without `AppInitializer`). `core` initializes once globally, while each sub-container mount runs its own isolated initialization lifecycle and preserves the `loading` widget `State` across the `core -> container` transition.

```dart
class FeatureFlowPage extends StatefulWidget {
  const FeatureFlowPage({super.key});

  @override
  State<FeatureFlowPage> createState() => _FeatureFlowPageState();
}

class _FeatureFlowPageState extends State<FeatureFlowPage> {
  final _navKey = GlobalKey<NavigatorState>();
  late final ModuleContainer _container =
      Module.getModuleContainer('feature_flow')!;

  @override
  Widget build(BuildContext context) {
    return ModuleContainerInitializer(
      moduleContainer: _container,
      loading: const Center(child: CircularProgressIndicator()),
      child: Navigator(
        key: _navKey,
        initialRoute: '/feature/home',
        // Bind routeParser context dynamically to this Navigator's currentContext
        onGenerateRoute: _container.generateRouteFactoryOf(_navKey),
      ),
    );
  }
}
```

To look up the enclosing container from any descendant `BuildContext`:

```dart
final nearest = context.findModuleContainer(); // ModuleContainer?
final byId = context.findModuleContainer('feature_flow'); // ModuleContainer?
final required = context.getModuleContainer('feature_flow'); // throws StateError if missing
```

---

## 🛠️ Core Concepts

### 1. Container Hierarchy (`core`, `app`, and Sub-Containers)

- **`core` (`kCoreContainerId`)**: Global singleton for headless foundational initialization (SDKs, storage, etc.). Guaranteed to execute **once per process** even across repeated sub-container mounts. Pages, routes, route parsers, legacy widget initializers, and parent assignment are disallowed on `core`.
- **`app` (`kAppContainerId`)**: Global singleton root app container managed by `AppInitializer`. Shares a single active session while mounted and creates a fresh session after all mounts unmount.
- **Sub-Containers**: Append-only containers registered via `Module.registerModule(containerId: ..., module: ...)`. You may declare a parent via `container.parentContainerId = parentId` before initialization (empty, self, duplicate, cyclic, initialized, `app`, and `core` mutations are rejected).
  - If a module declares a `requiredDependencies` entry owned by a non-`core` parent container, that parent must be mounted in the ancestor widget tree (otherwise a `StateError` is thrown).
  - If a module declares an `optionalDependencies` entry owned by a non-`core` parent container, it waits when the parent is mounted and skips when unmounted.

### 2. Module Dependencies & Topological Execution

- **`requiredDependencies`**: Mandatory module dependencies. Missing dependencies at initialization throw a `StateError` (including parent-container hints if an explicitly configured parent container is unregistered).
- **`optionalDependencies`**: Optional dependencies. If registered in the same container (or mounted parent container), `an_modules` ensures it finishes before the dependent module starts.
- **Transactional Initialization**: `ModuleContainer._initialize()` runs lazily in `State.initState()` and rolls back partial state on failure so containers are never stuck half-initialized.

### 3. Pages, Routes & Page Wrapper

- **`pages`**: Maps route names to `MPageBuilder` (`Widget Function(Object? arguments)`). Duplicate page/route names across modules in the same container are caught in debug mode.
- **`pageWrapper`**: Wraps every page inside the module with a specified Widget (useful for injecting ViewModels, Providers, or Theme overrides).
- **`routes`**: Allows registering custom `PageRoute` instances (e.g., custom transitions) via `MPageRouteBuilder`.
- **`routeParser`**: Provides route parsing and interception per module with built-in circular-redirect detection. Prefer `generateRouteFactoryOf(navigatorKey)` in nested `Navigator`s so `routeParser` receives the `BuildContext` of that specific `Navigator`.

> ⚠️ **Important Note:**
> If you are using the `material_ui` package (or require custom Material route transitions without importing `package:flutter/material.dart` directly in `an_modules`), you must explicitly specify `ModuleContainer.pageRouteGenerator` (e.g., `Module.app.pageRouteGenerator = (settings, content) => MaterialPageRoute(settings: settings, builder: (_) => content);`). Updating `pageRouteGenerator` takes effect even after `generateRouteFactory` has been cached.

### 4. Module Extension Configurations (`otherConfigs`)

Modules can declare custom metadata or configs upon instantiation:

```dart
Module(
  name: 'order_module',
  otherConfigs: {
    'tab_index': 2,
    'tab_icon': Icons.shopping_cart,
  },
  pages: { ... },
);
```

Retrieve registered module configurations across any initialized container:

```dart
final configs = Module.app.getAllModulesOtherConfigByKey<int>('tab_index');
```

---

## 🔗 Related Ecosystem

- [an_modules_common](https://pub.dev/packages/an_modules_common) - Recommended common utilities and base configurations for `an_modules`.
- [Mason](https://pub.dev/packages/mason_cli) - Code generator for quickly scaffolding `an_modules` template bricks.
- [anlifecycle](https://pub.dev/packages/anlifecycle) - Lifecycle awareness and management for Flutter.
- [cancellable](https://pub.dev/packages/cancellable) - Cancellable async operation management.
- [an_lifecycle_cancellable](https://pub.dev/packages/an_lifecycle_cancellable) - Automatic cancellation bound to lifecycle states.
- [an_viewmodel](https://pub.dev/packages/an_viewmodel) - Lifecycle-aware ViewModel state management.
