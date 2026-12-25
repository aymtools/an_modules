part of 'modules.dart';

/// 用于在 [MIContext.copyWith] 中区分“未传入参数”与“显式传入 null”。
const Object _kUnset = Object();

/// 当初始化执行器尝试读取 [MIContext.context]，但当前没有任何存活挂载点时抛出的内部异常。
class _NoActiveContextException extends StateError {
  _NoActiveContextException()
      : super('No active BuildContext available for MIContext');
}

/// 单次模块初始化执行的上下文快照，提供重试次数、最近错误与堆栈及动态 `BuildContext` 访问。
class MIContext {
  /// 运行期动态提供当前可用 [BuildContext] 的回调；任务结束进入 `finally` 后会被置空以防泄露。
  BuildContext? Function()? _contextProvider;

  /// 已重试次数（首次执行为 `0`）。
  final int count;

  /// 最近一次初始化失败时捕获的异常对象；重试或未出错时为 `null`。
  final Object? lastError;

  /// 最近一次初始化失败时捕获的堆栈信息；重试或未出错时为 `null`。
  final StackTrace? lastStackTrace;

  MIContext({
    required this.count,
    this.lastError,
    this.lastStackTrace,
  });

  /// 当前是否处于重试执行阶段。
  bool get isRetry => count > 0;

  /// 获取当前存活挂载点对应的 [BuildContext]。
  ///
  /// 若任务已结束或所有挂载点均已卸载，将抛出 [_NoActiveContextException]。
  BuildContext get context {
    final ctx = _contextProvider?.call();
    if (ctx == null) {
      throw _NoActiveContextException();
    }
    return ctx;
  }

  /// 复制并更新字段；[lastError] 与 [lastStackTrace] 显式传 `null` 时会被清空。
  MIContext copyWith({
    int? count,
    Object? lastError = _kUnset,
    Object? lastStackTrace = _kUnset,
  }) {
    return MIContext(
      count: count ?? this.count,
      lastError: identical(lastError, _kUnset) ? this.lastError : lastError,
      lastStackTrace: identical(lastStackTrace, _kUnset)
          ? this.lastStackTrace
          : lastStackTrace as StackTrace?,
    );
  }
}

/// 单个模块初始化任务的状态机枚举。
enum MIState {
  /// 等待前置依赖满足后执行。
  idle,

  /// 正在执行异步/同步初始化逻辑。
  running,

  /// 执行失败且存在 `initializerErrorBuilder`，等待用户决定重试或忽略。
  waitingUser,

  /// 已完成（含正常成功、无 errorBuilder 忽略异常、以及用户主动 ignore）。
  success,
}

/// 提供给 `initializerErrorBuilder` 用于控制失败任务的句柄。
class MIController {
  MIController._(this._runner, this._taskId);

  final _ModuleContainerInitRunner _runner;
  final String _taskId;

  /// 重试失败的初始化任务（递增 `count` 并清空 `lastError`/`lastStackTrace`）。
  void retry() => _runner.retry(_taskId);

  /// 忽略当前任务失败，将其标记为 `success` 并继续调度后续依赖任务。
  void ignore() => _runner.ignore(_taskId);
}

/// 模块异步/同步初始化执行器签名。
typedef MInitializerExecutor = FutureOr<void> Function(
  MIContext attempt,
);

/// 模块初始化失败时的错误 UI 构建器签名。
typedef MInitializerErrorBuilder = Widget Function(
  BuildContext context,
  Object error,
  MIContext attempt,
  MIController controller,
);

/// 单个模块在某个 `_ModuleContainerInitRunner` 中的运行时任务包装。
class _MITask {
  final Module task;
  MIContext attempt;
  MIState state;

  String get id => task.name;

  _MITask(this.task)
      : attempt = MIContext(count: 0),
        state = MIState.idle;

  List<String> get requiredDependencies => task.requiredDependencies;

  List<String> get optionalDependencies => task.optionalDependencies;

  List<String> get dependencies =>
      [...requiredDependencies, ...optionalDependencies];

  MInitializerErrorBuilder? get errorBuilder => task.initializerErrorBuilder;

  MInitializerExecutor? get executor => task.initializerExecutor;
}

/// 独立的容器初始化执行器：与 `ModuleContainer` 解耦，每次挂载可创建独立实例。
///
/// 负责按拓扑顺序与跨容器父依赖调度任务、隔离并发挂载状态、管理错误重试及广播状态变化。
class _ModuleContainerInitRunner {
  _ModuleContainerInitRunner(
    this.container, {
    BuildContext? Function()? contextProvider,
  }) : _externalContextProvider = contextProvider {
    container._initialize();
    for (final module in container._sortedModules) {
      _tasks[module.name] = _MITask(module);
    }
  }

  final _ModuleContainer container;

  /// 单例会话（`core`/`app`）传入的外部动态上下文提供器；普通挂载为 `null` 并使用 [_context]。
  final BuildContext? Function()? _externalContextProvider;

  final Map<String, _MITask> _tasks = {};
  final StreamController<void> _changed = StreamController.broadcast();
  final Set<Completer<void>> _runWaiters = {};

  /// 当前祖先 Widget 树中已就绪的父容器 runner 映射（key 为容器 id）。
  final Map<String, _ModuleContainerInitRunner> _ancestorRunners = {};

  /// 当前祖先 Widget 树中已挂载、但仍处于 `core` 前置等待阶段的父容器 id 集合。
  final Set<String> _pendingAncestorIds = {};

  /// 对祖先 runner `changes` 流的订阅，父容器状态推进时触发本容器重新调度。
  final Map<String, StreamSubscription<void>> _ancestorSubscriptions = {};

  BuildContext? _context;
  bool _isDisposed = false;

  /// 任务状态变化广播流。
  Stream<void> get changes => _changed.stream;

  /// 当前执行器是否已销毁。
  bool get isDisposed => _isDisposed;

  /// 查询指定模块任务是否已处于 [MIState.success] 状态。
  bool isTaskSuccess(String moduleName) =>
      _tasks[moduleName]?.state == MIState.success;

  /// 获取当前有效的 [BuildContext]；已销毁或未挂载时返回 `null`。
  BuildContext? get _activeContext {
    if (_isDisposed) return null;
    if (_externalContextProvider != null) {
      return _externalContextProvider();
    }
    final ctx = _context;
    if (ctx == null || !ctx.mounted) return null;
    return ctx;
  }

  /// 是否全部任务已完成（空容器视为已完成）。
  bool get isDone {
    return _tasks.isEmpty ||
        _tasks.values.every((e) => e.state == MIState.success);
  }

  /// 是否仍存在未完成的任务。
  bool get hasNext {
    return _tasks.isNotEmpty &&
        _tasks.values.any((e) => e.state != MIState.success);
  }

  /// 返回首个处于 [MIState.waitingUser] 状态的任务，用于渲染错误 UI。
  _MITask? get firstWaitingTask {
    for (final task in _tasks.values) {
      if (task.state == MIState.waitingUser) {
        return task;
      }
    }
    return null;
  }

  /// 绑定普通挂载点对应的 [BuildContext]。
  void attachContext(BuildContext context) {
    _context = context;
  }

  /// 更新祖先容器 runner 与 pending 集合，并维护对应的变更订阅。
  void updateAncestorRunners(
    Map<String, _ModuleContainerInitRunner> runners, {
    Set<String> pendingAncestorIds = const {},
  }) {
    if (_isDisposed) return;

    _pendingAncestorIds
      ..clear()
      ..addAll(pendingAncestorIds);

    final removedKeys = _ancestorRunners.keys
        .where((id) =>
            !runners.containsKey(id) || _ancestorRunners[id] != runners[id])
        .toList();
    for (final id in removedKeys) {
      _ancestorRunners.remove(id);
      _ancestorSubscriptions.remove(id)?.cancel();
    }

    var added = false;
    for (final entry in runners.entries) {
      final id = entry.key;
      final runner = entry.value;
      if (_ancestorRunners[id] == runner) continue;
      _ancestorRunners[id] = runner;
      _ancestorSubscriptions[id] = runner.changes.listen((_) {
        if (!_isDisposed) {
          _schedule();
        }
      });
      added = true;
    }

    if (added && hasNext) {
      _schedule();
    }
  }

  void _notifyChanged() {
    if (!_isDisposed && !_changed.isClosed) {
      _changed.add(null);
    }
  }

  void _completeRunWaiters() {
    if (_runWaiters.isEmpty) return;
    final waiters = List<Completer<void>>.from(_runWaiters);
    _runWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) {
        waiter.complete();
      }
    }
  }

  /// 触发调度并等待所有任务进入 `success` 状态（或执行器被销毁）。
  Future<void> runAll() async {
    if (_isDisposed || isDone) return;

    final completer = Completer<void>();
    _runWaiters.add(completer);

    try {
      _schedule();
      if (!_isDisposed && hasNext && !completer.isCompleted) {
        await completer.future;
      }
    } finally {
      _runWaiters.remove(completer);
    }
  }

  /// 将等待用户处理的任务重置为 `idle` 并重新调度执行。
  void retry(String id) {
    if (_isDisposed) return;
    final task = _tasks[id];
    if (task == null || task.state != MIState.waitingUser) return;
    task.attempt = task.attempt.copyWith(
      count: task.attempt.count + 1,
      lastError: null,
      lastStackTrace: null,
    );
    task.state = MIState.idle;
    _notifyChanged();
    _schedule();
  }

  /// 将等待用户处理的任务直接标记为 `success` 并继续调度后续任务。
  void ignore(String id) {
    if (_isDisposed) return;
    final task = _tasks[id];
    if (task == null || task.state != MIState.waitingUser) return;
    task.state = MIState.success;
    _notifyChanged();
    _schedule();
  }

  /// 创建绑定到指定任务 id 的 [MIController]。
  MIController controllerOf(String id) {
    return MIController._(this, id);
  }

  /// 迭代调度所有满足依赖的 `idle` 任务。
  ///
  /// 对没有 `executor` 的任务采用循环推进而非递归调用，防止长依赖链导致栈溢出，
  /// 并在一轮同步推进结束后合并发出通知。
  void _schedule() {
    if (_isDisposed) return;
    var anySyncSuccess = false;
    var progressed = true;
    while (progressed && !_isDisposed) {
      progressed = false;
      for (final task in _tasks.values) {
        if (_isDisposed) return;
        if (!_canRun(task)) continue;
        final executor = task.executor;
        if (executor == null) {
          task.state = MIState.success;
          anySyncSuccess = true;
          progressed = true;
          continue;
        }
        _run(task, executor);
      }
    }
    if (anySyncSuccess) {
      _notifyChanged();
    }
    if (!_isDisposed && isDone) {
      _completeRunWaiters();
    }
  }

  Never _throwMissingParent(String ownerId, String dep) {
    throw StateError(
      'Parent container "$ownerId" required by "${container.id}" '
      '(for dependency "$dep") is not mounted in ancestor widget tree',
    );
  }

  /// 同步校验所有未完成任务的必选跨容器父依赖是否在祖先树中存在（`core` 与 `pending` 除外）。
  ///
  /// 在 `_MInitializerState._bindContext` 启动 runner 之前调用，确保布局错误能立即暴露，
  /// 不会提前启动任何子容器模块，也不会隐式初始化父容器。
  void validateParentDependencies() {
    if (_isDisposed) return;
    for (final task in _tasks.values) {
      if (task.state == MIState.success) continue;
      for (final dep in task.requiredDependencies) {
        final ownerId = container._ownerContainerIdInParents(dep);
        if (ownerId == null || ownerId == kCoreContainerId) continue;
        if (!_ancestorRunners.containsKey(ownerId) &&
            !_pendingAncestorIds.contains(ownerId)) {
          _throwMissingParent(ownerId, dep);
        }
      }
    }
  }

  /// 检查跨容器父依赖 [dep] 是否已满足。
  ///
  /// - `ownerId == kCoreContainerId`：`core` 不通过 `_ModuleContainerScope` 暴露，直接查询
  ///   `_coreInitSession._runner`；若尚未完成且为必选依赖则抛 [StateError]，可选依赖则跳过。
  /// - 非 `core` 父容器已挂载：返回其 `isTaskSuccess(dep)`。
  /// - 非 `core` 父容器位于 `_pendingAncestorIds`（正在等 `core` 前置完成）：返回 `false` 等待。
  /// - 非 `core` 父容器未挂载：必选依赖抛 [StateError]，可选依赖直接放行。
  bool _isParentDepSatisfied(String dep, {required bool isRequired}) {
    final ownerId = container._ownerContainerIdInParents(dep);
    if (ownerId == null) return false;
    if (ownerId == kCoreContainerId) {
      final coreRunner = _coreInitSession._runner;
      if (coreRunner != null && coreRunner.isTaskSuccess(dep)) {
        return true;
      }
      if (!isRequired) return true;
      throw StateError(
        'Core container task "$dep" required by "${container.id}" '
        'has not completed yet. Ensure ModuleContainerInitializer is mounted '
        'to initialize core first.',
      );
    }
    final ownerRunner = _ancestorRunners[ownerId];
    if (ownerRunner == null) {
      if (_pendingAncestorIds.contains(ownerId)) {
        return false;
      }
      if (!isRequired) return true;
      _throwMissingParent(ownerId, dep);
    }
    return ownerRunner.isTaskSuccess(dep);
  }

  /// 判断指定任务当前是否满足全部必选与可选依赖并可开始执行。
  bool _canRun(_MITask task) {
    if (task.state != MIState.idle) return false;

    for (final dep in task.requiredDependencies) {
      if (container._depForParent(dep)) {
        if (!_isParentDepSatisfied(dep, isRequired: true)) return false;
        continue;
      }
      if (_tasks[dep]?.state != MIState.success) return false;
    }
    for (final dep in task.optionalDependencies) {
      if (container._depForParent(dep)) {
        if (!_isParentDepSatisfied(dep, isRequired: false)) return false;
        continue;
      }
      if (!_tasks.containsKey(dep)) continue;
      if (_tasks[dep]?.state != MIState.success) return false;
    }
    return true;
  }

  /// 异步执行单个任务，处理成功、无可用上下文回退、错误等待与忽略逻辑。
  void _run(_MITask task, MInitializerExecutor executor) async {
    if (_isDisposed) return;

    task.state = MIState.running;
    _notifyChanged();

    final attempt = task.attempt;
    attempt._contextProvider = () => _activeContext;

    try {
      await executor(attempt);
      if (_isDisposed) return;
      task.state = MIState.success;
      _notifyChanged();
      _schedule();
    } catch (error, stackTrace) {
      if (_isDisposed) return;
      if (error is _NoActiveContextException && _activeContext == null) {
        // 执行期间所有挂载点均被卸载：不静默标为 success，也不污染 waitingUser，退回 idle 等下次挂载继续。
        task.state = MIState.idle;
        _notifyChanged();
        return;
      }
      if (task.errorBuilder != null) {
        task.attempt = attempt.copyWith(
          lastError: error,
          lastStackTrace: stackTrace,
        );
        task.state = MIState.waitingUser;
        _notifyChanged();
      } else {
        // 未提供 errorBuilder 时按约定忽略异常并继续调度后续任务。
        task.state = MIState.success;
        _notifyChanged();
        _schedule();
      }
    } finally {
      attempt._contextProvider = null;
    }
  }

  /// 释放执行器资源、取消祖先订阅、解绑上下文提供器并唤醒等待方。
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _context = null;
    for (final sub in _ancestorSubscriptions.values) {
      sub.cancel();
    }
    _ancestorSubscriptions.clear();
    _ancestorRunners.clear();
    _pendingAncestorIds.clear();
    for (final task in _tasks.values) {
      task.attempt._contextProvider = null;
    }
    _completeRunWaiters();
    _changed.close();
  }
}

/// 独立的单例初始化会话协调器，专门用于 `core` 与 `app`。
///
/// 当 [persistent] 为 `true`（如 `core`）时，即使全部挂载点都已卸载也不会销毁 runner，
/// 确保全局永远只初始化一次；当为 `false`（如 `app`）时，最后一个挂载点卸载后销毁 runner，
/// 下次重新挂载时将创建新会话。
class _SingletonInitSession {
  _SingletonInitSession(this.container, {this.persistent = false});

  final _ModuleContainer container;
  final bool persistent;
  _ModuleContainerInitRunner? _runner;
  final List<_ContainerContextHandle> _handles = [];

  /// 懒创建并复用当前会话对应的 runner。
  _ModuleContainerInitRunner get runner => _runner ??=
      _ModuleContainerInitRunner(container, contextProvider: _activeContext);

  /// 按 LIFO 顺序返回最新的有效挂载点上下文。
  BuildContext? _activeContext() {
    for (var i = _handles.length - 1; i >= 0; i--) {
      final ctx = _handles[i].context;
      if (ctx.mounted) {
        return ctx;
      }
    }
    return null;
  }

  /// 登记一个新的挂载点并返回对应句柄。
  _ContainerContextHandle acquire(BuildContext context) {
    final handle = _ContainerContextHandle(context);
    _handles.add(handle);
    return handle;
  }

  /// 释放挂载点句柄；非持久化会话在无存活挂载点时销毁 runner。
  void release(_ContainerContextHandle handle) {
    final removed = _handles.remove(handle);
    if (!persistent && removed && _handles.isEmpty) {
      final current = _runner;
      _runner = null;
      current?.dispose();
    }
  }
}

/// `core` 全局持久化会话：保证整个进程生命周期仅初始化一次。
final _SingletonInitSession _coreInitSession =
    _SingletonInitSession(_core, persistent: true);

/// `app` 活跃周期会话：全部挂载卸载后释放，下次挂载重新初始化。
final _SingletonInitSession _appInitSession = _SingletonInitSession(_app);

/// 获取指定容器对应的单例会话；普通子容器返回 `null`。
_SingletonInitSession? _singletonSessionOf(_ModuleContainer container) {
  if (identical(container, _core)) return _coreInitSession;
  if (identical(container, _app)) return _appInitSession;
  return null;
}

/// 驱动单个容器初始化并渲染 loading / error / onSuccess 的内部 Widget。
class _MInitializer extends StatefulWidget {
  final _ModuleContainer moduleContainer;
  final WidgetBuilder onSuccess;
  final WidgetBuilder loading;

  /// 是否在自身子树外层暴露携带 `runner` 的 [_ModuleContainerScope]。
  ///
  /// 外层前置 `core` 阶段设为 `false`，避免污染 `BuildContext.findModuleContainer()` 结果。
  final bool exposeRunnerScope;

  const _MInitializer({
    required this.moduleContainer,
    required this.onSuccess,
    required this.loading,
    this.exposeRunnerScope = true,
  });

  @override
  State<_MInitializer> createState() => _MInitializerState();
}

class _MInitializerState extends State<_MInitializer> {
  late _ModuleContainerInitRunner _runner;
  _SingletonInitSession? _singletonSession;
  _ContainerContextHandle? _sessionHandle;
  _ContainerContextHandle? _routeContextHandle;
  StreamSubscription<void>? _subscription;
  bool _started = false;
  bool _isStarting = false;

  void _setupRunner(_ModuleContainer container) {
    final session = _singletonSessionOf(container);
    _singletonSession = session;
    final runner = session?.runner ?? _ModuleContainerInitRunner(container);
    _runner = runner;
    _subscription = runner.changes.listen((_) {
      if (!_isStarting && mounted) {
        setState(() {});
      }
    });
  }

  /// 收集祖先 Widget 树中的所有非自身 [_ModuleContainerScope] 并建立 InheritedElement 依赖。
  ///
  /// 直接调用 `dependOnInheritedElement` 而非 `dependOnInheritedWidgetOfExactType`，
  /// 避免被当前 `ModuleContainerInitializer` 自身的 scope 遮蔽，确保祖先 scope 变化时能触发重绑。
  ({
    Map<String, _ModuleContainerInitRunner> runners,
    Set<String> pendingIds,
  }) _collectAncestorScopes(_ModuleContainer container) {
    final runners = <String, _ModuleContainerInitRunner>{};
    final pendingIds = <String>{};
    context.visitAncestorElements((element) {
      final w = element.widget;
      if (w is _ModuleContainerScope &&
          !identical(w.moduleContainer, container)) {
        if (element is InheritedElement) {
          context.dependOnInheritedElement(element);
        }
        final id = w.moduleContainer.id;
        if (w.runner != null) {
          runners.putIfAbsent(id, () => w.runner!);
        } else {
          pendingIds.add(id);
        }
      }
      return true;
    });
    pendingIds.removeAll(runners.keys);
    return (runners: runners, pendingIds: pendingIds);
  }

  void _bindContext(_ModuleContainer container) {
    if (!identical(container, _core)) {
      _routeContextHandle ??=
          _ContainerContextRegistry.register(container, context);
    }
    final session = _singletonSession;
    if (session != null) {
      _sessionHandle ??= session.acquire(context);
    } else {
      _runner.attachContext(context);
    }
    if (!identical(container, _core)) {
      final scopes = _collectAncestorScopes(container);
      _runner.updateAncestorRunners(
        scopes.runners,
        pendingAncestorIds: scopes.pendingIds,
      );
      _runner.validateParentDependencies();
    }
  }

  void _startRunner() {
    _isStarting = true;
    try {
      _runner.runAll();
    } finally {
      _isStarting = false;
    }
  }

  void _teardownRunner(_ModuleContainer container) {
    _subscription?.cancel();
    _subscription = null;

    final routeHandle = _routeContextHandle;
    _routeContextHandle = null;
    if (routeHandle != null) {
      _ContainerContextRegistry.unregister(container, routeHandle);
    }

    final session = _singletonSession;
    final sessionHandle = _sessionHandle;
    _singletonSession = null;
    _sessionHandle = null;
    if (session != null) {
      if (sessionHandle != null) {
        session.release(sessionHandle);
      }
    } else {
      _runner.dispose();
    }
  }

  @override
  void initState() {
    super.initState();
    _setupRunner(widget.moduleContainer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindContext(widget.moduleContainer);
    if (!_started) {
      _started = true;
      _startRunner();
    }
  }

  @override
  void didUpdateWidget(covariant _MInitializer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.moduleContainer != widget.moduleContainer) {
      _teardownRunner(oldWidget.moduleContainer);
      _setupRunner(widget.moduleContainer);
      _bindContext(widget.moduleContainer);
      _started = true;
      _startRunner();
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (_runner.isDone) {
      content = widget.onSuccess(context);
    } else {
      final firstWaiting = _runner.firstWaitingTask;
      if (firstWaiting != null) {
        content = firstWaiting.task.initializerErrorBuilder!(
          context,
          firstWaiting.attempt.lastError!,
          firstWaiting.attempt,
          _runner.controllerOf(firstWaiting.id),
        );
      } else {
        content = widget.loading(context);
      }
    }
    if (!widget.exposeRunnerScope) {
      return content;
    }
    return _ModuleContainerScope(
      moduleContainer: widget.moduleContainer,
      runner: _runner,
      child: content,
    );
  }

  @override
  void dispose() {
    _teardownRunner(widget.moduleContainer);
    super.dispose();
  }
}
