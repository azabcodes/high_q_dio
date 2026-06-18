import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as path;

import '../../high_q_dio_exports.dart';

// --- Interfaces ---

abstract class INetworkTransport {
  Future<Response<dynamic>> execute<T>(
    String endPoint,
    RequestMethod method,
    RequestConfig<T>? config,
    String requestId,
    CancelToken cancelToken,
  );
  CancellationManager get cancellationManager;
}

abstract class ICacheEngine {
  T? get<T>(String key);
  CacheEntry<T>? getEntry<T>(String key);
  void set<T>(
    String key,
    T data, {
    Duration duration,
    Duration staleDuration,
    List<String> tags,
  });
  void invalidate(String key);
  void evict(String key);
  void invalidateByTag(String tag);
  void clear();
  Stream<String> get invalidationStream;
}

abstract class IPersistenceStorage {
  Future<void> set(String key, dynamic value);
  Future<dynamic> get(String key);
  Future<void> remove(String key);
  Future<void> clear();
}

abstract class IRequestDeduplicator {
  Future<T> joinOrCreate<T>(String key, Future<T> Function() requestBuilder);
}

abstract class ILifecycleAdapter {
  Stream<bool> get focusStream;
  Stream<bool> get connectivityStream;
  void dispose();
}

// --- Utilities ---

class StructuralSharing {
  static T replaceEqualDeep<T>(
    dynamic oldData,
    dynamic newData, [
    Map<dynamic, dynamic>? visited,
  ]) {
    if (oldData == null) return newData as T;
    if (identical(oldData, newData)) return oldData as T;

    visited ??= HashMap<dynamic, dynamic>.identity();
    if (visited.containsKey(newData)) return visited[newData] as T;

    if (oldData is List && newData is List) {
      if (oldData.length != newData.length) return newData as T;
      bool changed = false;
      final newList = List.generate(newData.length, (i) {
        final item = replaceEqualDeep(oldData[i], newData[i], visited);
        if (!identical(item, oldData[i])) changed = true;
        return item;
      });
      final result = changed ? newList : oldData;
      visited[newData] = result;
      return result as T;
    }

    if (oldData is Map && newData is Map) {
      if (oldData.length != newData.length) return newData as T;
      bool changed = false;
      final newMap = <dynamic, dynamic>{};
      for (final key in newData.keys) {
        if (!oldData.containsKey(key)) {
          changed = true;
          newMap[key] = newData[key];
          continue;
        }
        final item = replaceEqualDeep(oldData[key], newData[key], visited);
        if (!identical(item, oldData[key])) changed = true;
        newMap[key] = item;
      }
      final result = changed ? newMap : oldData;
      visited[newData] = result;
      return result as T;
    }

    if (oldData is Set && newData is Set) {
      if (oldData.length != newData.length) return newData as T;
      if (setEquals(oldData, newData)) return oldData as T;
      visited[newData] = newData;
      return newData as T;
    }

    return (oldData == newData ? oldData : newData) as T;
  }
}

/// Fine-grained Scheduler Lanes inspired by React Fiber.
enum SchedulerLane { sync, userBlocking, normal, transition, background, idle }

class _ScheduledTask {
  final VoidCallback callback;
  final SchedulerLane originalLane;
  SchedulerLane effectiveLane;
  int age = 0;

  _ScheduledTask(this.callback, this.originalLane)
    : effectiveLane = originalLane;

  void reset() {
    age = 0;
    effectiveLane = originalLane;
  }
}

/// Runtime Tracing System for DevTools and Analytics.
class RuntimeTracer {
  static final StreamController<Map<String, dynamic>> _controller =
      StreamController.broadcast();
  static Stream<Map<String, dynamic>> get events => _controller.stream;

  static void trace(
    String category,
    String name, [
    Map<String, dynamic>? metadata,
  ]) {
    if (kReleaseMode) return;
    _controller.add({
      'timestamp': DateTime.now().toIso8601String(),
      'category': category,
      'name': name,
      if (metadata != null) ...metadata,
    });
  }
}

/// Global Reactive Context for Automatic Dependency Tracking and Suspense Orchestration.
class ReactiveContext {
  static final List<QueryObserver<dynamic>> _trackingStack = [];

  static void push(QueryObserver<dynamic> observer) =>
      _trackingStack.add(observer);
  static QueryObserver<dynamic>? pop() =>
      _trackingStack.isEmpty ? null : _trackingStack.removeLast();
  static QueryObserver<dynamic>? get current =>
      _trackingStack.isEmpty ? null : _trackingStack.last;
}

/// Advanced Concurrent Scheduler with Lane-based Execution and Starvation Protection.
class RuntimeScheduler {
  final Map<SchedulerLane, ListQueue<_ScheduledTask>> _queues = {
    for (var l in SchedulerLane.values) l: ListQueue<_ScheduledTask>(),
  };

  bool _isScheduled = false;
  bool _scheduledAsMicrotask = false;
  int _flushCounter = 0;

  static const Duration _normalDeadline = Duration(milliseconds: 10);
  static const Duration _userBlockingDeadline = Duration(milliseconds: 16);

  static const int _agingThreshold = 5;
  static const int _maxTasksPerLanePerFlush = 100;

  final Stopwatch _stopwatch = Stopwatch();
  int _lastLaneIndex = 0;
  int _transactionCounter = 0;

  int nextTransactionId() => ++_transactionCounter;

  void schedule(
    VoidCallback task, [
    SchedulerLane lane = SchedulerLane.normal,
  ]) {
    if (lane == SchedulerLane.sync) {
      _executeTaskSync(task);
      return;
    }

    _queues[lane]!.addLast(_ScheduledTask(task, lane));

    if (!_isScheduled) {
      _isScheduled = true;
      final capturedEpoch = _flushCounter;

      if (lane == SchedulerLane.userBlocking) {
        _scheduledAsMicrotask = true;
        scheduleMicrotask(() => _flush(capturedEpoch));
      } else {
        _scheduledAsMicrotask = false;
        Future.delayed(Duration.zero, () => _flush(capturedEpoch));
      }
    } else if (lane == SchedulerLane.userBlocking && !_scheduledAsMicrotask) {
      _scheduledAsMicrotask = true;
      final capturedEpoch = _flushCounter;
      scheduleMicrotask(() => _flush(capturedEpoch));
    }
  }

  Future<void> _flush(int capturedEpoch) async {
    if (capturedEpoch != _flushCounter) return;

    _isScheduled = false;
    _scheduledAsMicrotask = false;
    _flushCounter++;

    final lanes = SchedulerLane.values;
    final startIndex = _lastLaneIndex;

    _performAging();

    for (int i = 0; i < lanes.length; i++) {
      final currentIdx = (startIndex + i) % lanes.length;
      final lane = lanes[currentIdx];

      if (lane == SchedulerLane.sync) continue;

      final queue = _queues[lane]!;
      if (queue.isEmpty) continue;

      _stopwatch.reset();
      _stopwatch.start();

      final deadline = (lane == SchedulerLane.userBlocking)
          ? _userBlockingDeadline
          : _normalDeadline;

      int tasksProcessedInLane = 0;

      while (queue.isNotEmpty) {
        if (_stopwatch.elapsed > deadline ||
            tasksProcessedInLane >= _maxTasksPerLanePerFlush) {
          _stopwatch.stop();
          _lastLaneIndex = currentIdx;

          await Future.delayed(Duration.zero);
          if (!_isScheduled) {
            _isScheduled = true;
            _scheduledAsMicrotask = true;
            final nextEpoch = _flushCounter;
            scheduleMicrotask(() => _flush(nextEpoch));
          }
          return;
        }

        final task = queue.removeFirst();
        _executeTask(task);
        tasksProcessedInLane++;
      }
      _stopwatch.stop();
    }
  }

  void _performAging() {
    for (final lane in [
      SchedulerLane.transition,
      SchedulerLane.background,
      SchedulerLane.idle,
    ]) {
      final queue = _queues[lane]!;
      if (queue.isEmpty) continue;

      final escalated = <_ScheduledTask>[];
      final remaining = ListQueue<_ScheduledTask>();

      while (queue.isNotEmpty) {
        final task = queue.removeFirst();
        task.age++;
        if (task.age >= _agingThreshold) {
          task.effectiveLane = SchedulerLane.normal;
          escalated.add(task);
        } else {
          remaining.addLast(task);
        }
      }

      queue.addAll(remaining);

      for (final task in escalated) {
        _queues[SchedulerLane.normal]!.addLast(task);
      }
    }
  }

  void _executeTaskSync(VoidCallback callback) {
    try {
      callback();
    } catch (e) {
      if (kDebugMode) print('[RuntimeScheduler] Sync task failed: $e');
    }
  }

  void _executeTask(_ScheduledTask task) {
    try {
      task.callback();
    } catch (e) {
      if (kDebugMode) print('[RuntimeScheduler] Task failed: $e');
    } finally {
      task.reset();
    }
  }
}

// --- Transaction Context System ---

class TransactionContext {
  final int id;
  int depth = 0;
  TransactionContext(this.id);
}

// --- Query Management Core ---

enum QueryProperty {
  data,
  error,
  status,
  isStale,
  isFetching,
  version,
  generation,
}

abstract class BaseQueryRecord<T> {
  String get key;
  QueryObserver<T> get observer;
  QueryOptions get options;
  dynamic get descriptor;
  bool get isLocked;
  FutureResult<T>? get lockFuture;
  void dispose();
}

class QueryRecord<T> implements BaseQueryRecord<T> {
  @override
  final String key;
  @override
  final QueryObserver<T> observer;
  @override
  QueryOptions options;
  @override
  QueryDescriptor<T> descriptor;

  DateTime? lastFetchedAt;
  Timer? staleTimer;
  Timer? gcTimer;
  Timer? pollingTimer;
  bool structuralSharing;

  Completer<Either<Failure, T>>? _fetchLock;
  @override
  bool get isLocked => _fetchLock != null;
  @override
  FutureResult<T>? get lockFuture => _fetchLock?.future;

  void setLock(Completer<Either<Failure, T>> completer) =>
      _fetchLock = completer;
  void clearLock() => _fetchLock = null;

  QueryRecord({
    required this.key,
    required this.observer,
    required this.descriptor,
    this.options = const QueryOptions(),
    this.structuralSharing = true,
  });

  bool get isStale {
    if (lastFetchedAt == null) return true;
    return DateTime.now().difference(lastFetchedAt!) >= options.staleTime;
  }

  void scheduleStale(
    Duration delay,
    int generationId,
    Function(int gen) onStale,
  ) {
    staleTimer?.cancel();
    staleTimer = Timer(delay, () => onStale(generationId));
  }

  @override
  void dispose() {
    staleTimer?.cancel();
    gcTimer?.cancel();
    pollingTimer?.cancel();
    observer.dispose();
  }
}

class InfiniteQueryRecord<T, P> extends QueryRecord<List<List<T>?>> {
  final QueryDescriptor<List<T>> baseDescriptor;
  InfiniteQueryState<T, P> infiniteState;

  InfiniteQueryRecord({
    required super.key,
    required super.observer,
    required this.baseDescriptor,
    super.options,
    this.infiniteState = const InfiniteQueryState(),
  }) : super(
         descriptor: QueryDescriptor<List<List<T>?>>(
           endPoint: baseDescriptor.endPoint,
           parser: (json) async => [],
           config: baseDescriptor.config as RequestConfig<List<List<T>?>>?,
         ),
       );

  void updateInfinite(InfiniteQueryState<T, P> newState) {
    infiniteState = newState;
    observer.update(newState.base);
  }
}

/// Transactional-Coalesced Reactive Observer with Frame-based Delivery.
class QueryObserver<T> {
  QueryState<T> _state = const QueryState();
  QueryState<T> _lastPropagatedState = const QueryState();

  final RuntimeScheduler _scheduler;
  final TransactionContext? Function()? getGlobalTransaction;
  final VoidCallback? onDispose;
  final VoidCallback? onSubscribe;
  final VoidCallback? onUnsubscribe;
  bool _isDisposed = false;

  final Set<void Function(PropagationFrame<T> frame)> _listeners = {};
  final Map<QueryProperty, Set<void Function(PropagationFrame<T> frame)>>
  _propertyListeners = {for (var p in QueryProperty.values) p: {}};

  bool _pendingNotification = false;
  bool _isPropagating = false;
  bool _needsAnotherPass = false;
  QueryState<T>? _pendingSnapshot;
  int _propagationEpoch = 0;
  int _subscriptionVersion = 0;
  int? _activeTransactionId;

  int _batchDepth = 0;
  int _propagationDepth = 0;
  static const int _maxPropagationDepth = 50;

  SchedulerLane? _lastBatchLane;

  QueryObserver({
    required RuntimeScheduler scheduler,
    this.getGlobalTransaction,
    this.onDispose,
    this.onSubscribe,
    this.onUnsubscribe,
  }) : _scheduler = scheduler;

  /// Semantic Accessor with Suspense Awareness.
  /// If accessed during a computation and the state is 'loading', it signals the consumer.
  QueryState<T> get value {
    final consumer = ReactiveContext.current;
    if (consumer != null && consumer != this) {
      consumer._addDependency(this);
    }
    return _state;
  }

  QueryState<T> get state => _state;
  bool get isDisposed => _isDisposed;
  int get subscriberCount => _listeners.length;
  bool get hasListener => _listeners.isNotEmpty;

  // Dependency Management for Automatic Tracking
  final Set<QueryObserver<dynamic>> _dependencies = {};
  final Set<QueryObserver<dynamic>> _downstream = {};

  void _addDependency(QueryObserver<dynamic> dep) {
    if (_dependencies.add(dep)) {
      dep._addDownstream(this);
    }
  }

  void _addDownstream(QueryObserver<dynamic> observer) {
    _downstream.add(observer);
  }

  VoidCallback subscribe(
    void Function(PropagationFrame<T> frame) listener, {
    List<QueryProperty>? properties,
  }) {
    if (_isDisposed) return () {};
    final wasEmpty = _listeners.isEmpty;
    _listeners.add(listener);
    if (properties != null) {
      for (var p in properties) {
        _propertyListeners[p]!.add(listener);
      }
    } else {
      for (var p in QueryProperty.values) {
        _propertyListeners[p]!.add(listener);
      }
    }
    if (wasEmpty) onSubscribe?.call();

    final subVersion = ++_subscriptionVersion;
    _scheduler.schedule(() {
      if (_isDisposed ||
          !_listeners.contains(listener) ||
          subVersion != _subscriptionVersion) {
        return;
      }
      listener(PropagationFrame<T>(state: _state, epoch: 0));
    }, SchedulerLane.normal);

    return () {
      _subscriptionVersion++;
      _listeners.remove(listener);
      for (var p in QueryProperty.values) {
        _propertyListeners[p]!.remove(listener);
      }
      if (_listeners.isEmpty) onUnsubscribe?.call();
    };
  }

  VoidCallback subscribeSelector<R>(
    R Function(QueryState<T> state) selector,
    void Function(R value) listener, {
    bool Function(R oldVal, R newVal)? equality,
  }) {
    if (_isDisposed) return () {};
    R? lastValue;
    bool initialized = false;
    final compare =
        equality ??
        (o, n) {
          if (identical(o, n)) return true;
          return const DeepCollectionEquality().equals(o, n);
        };

    return subscribe((frame) {
      final newValue = selector(frame.state);
      if (!initialized || !compare(lastValue as R, newValue)) {
        initialized = true;
        lastValue = newValue;
        listener(newValue);
      }
    });
  }

  Stream<PropagationFrame<T>> get stream {
    if (_isDisposed) return const Stream.empty();
    late final StreamController<PropagationFrame<T>> controller;
    VoidCallback? unsubscribe;
    controller = StreamController<PropagationFrame<T>>(
      sync: true,
      onListen: () => unsubscribe = subscribe(
        (frame) => controller.isClosed ? null : controller.add(frame),
      ),
      onCancel: () => unsubscribe?.call(),
    );
    return controller.stream;
  }

  Stream<R> select<R>(
    R Function(QueryState<T> state) selector, {
    bool Function(R a, R b)? equality,
  }) {
    late final StreamController<R> controller;
    VoidCallback? unsubscribe;
    controller = StreamController<R>(
      sync: true,
      onListen: () => unsubscribe = subscribeSelector(
        selector,
        (value) => controller.isClosed ? null : controller.add(value),
        equality: equality,
      ),
      onCancel: () => unsubscribe?.call(),
    );
    return controller.stream;
  }

  int nextVersion() => _state.version + 1;

  void batch(VoidCallback fn, {SchedulerLane lane = SchedulerLane.normal}) {
    _batchDepth++;
    _lastBatchLane = lane;
    _activeTransactionId ??= _scheduler.nextTransactionId();

    try {
      fn();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0) {
        if (_pendingNotification) {
          _schedulePropagation(_lastBatchLane ?? lane, _activeTransactionId);
        }
        _activeTransactionId = null;
      }
    }
  }

  void update(
    QueryState<T> newState, {
    SchedulerLane lane = SchedulerLane.normal,
  }) {
    if (_isDisposed ||
        newState.version < _state.version ||
        newState.generation < _state.generation) {
      return;
    }

    if (_state == newState) return;

    _state = newState;
    _pendingSnapshot = _state;

    final globalTx = getGlobalTransaction?.call();
    if (_batchDepth > 0 || (globalTx != null && globalTx.depth > 0)) {
      _pendingNotification = true;
      if (globalTx != null) _activeTransactionId = globalTx.id;
      return;
    }

    if (_isPropagating) {
      _needsAnotherPass = true;
      return;
    }

    if (_pendingNotification) return;
    _schedulePropagation(lane, _activeTransactionId);
  }

  void _schedulePropagation(SchedulerLane lane, int? transactionId) {
    _pendingNotification = true;
    _scheduler.schedule(() => _performPropagation(lane, transactionId), lane);
  }

  void _performPropagation(SchedulerLane lane, int? transactionId) {
    if (_isDisposed) {
      _pendingNotification = false;
      return;
    }

    _isPropagating = true;
    _propagationEpoch++;

    RuntimeTracer.trace('Propagation', 'Wave Start', {
      'epoch': _propagationEpoch,
      'transactionId': transactionId,
      'lane': lane.name,
    });

    try {
      _propagationDepth++;

      if (_propagationDepth > _maxPropagationDepth) {
        if (kDebugMode) {
          print(
            '[QueryObserver] Critical Error: Max propagation depth exceeded! Current: $_propagationDepth',
          );
        }
        return;
      }

      final snapshot = _pendingSnapshot;
      if (snapshot == null) {
        _pendingNotification = false;
        return;
      }

      final effectiveChanges = _diff(_lastPropagatedState, snapshot);
      _lastPropagatedState = snapshot;

      _pendingNotification = false;
      _pendingSnapshot = null;

      if (effectiveChanges.isEmpty) return;

      final frame = PropagationFrame<T>(
        state: snapshot,
        epoch: _propagationEpoch,
        transactionId: transactionId,
      );

      final targetListeners = <void Function(PropagationFrame<T> frame)>{};
      for (var p in effectiveChanges) {
        targetListeners.addAll(_propertyListeners[p]!);
      }

      final listenersSnapshot =
          List<void Function(PropagationFrame<T> frame)>.unmodifiable(
            targetListeners,
          );

      for (final listener in listenersSnapshot) {
        try {
          listener(frame);
        } catch (e) {
          if (kDebugMode) print('[QueryObserver] Propagation error: $e');
        }
      }

      // Notify Downstream Derived Nodes (DAG Invalidation)
      for (final node in _downstream) {
        if (node is ComputedObserver) {
          node._markDirty();
        }
      }
    } finally {
      _propagationDepth--;
      final shouldReschedule = _needsAnotherPass && !_isDisposed;
      _isPropagating = false;
      _needsAnotherPass = false;

      if (shouldReschedule) {
        _pendingSnapshot = _state;
        _schedulePropagation(lane, transactionId);
      }
    }
  }

  Set<QueryProperty> _diff(QueryState<T> oldState, QueryState<T> newState) {
    final changed = <QueryProperty>{};
    if (oldState.data != newState.data) changed.add(QueryProperty.data);
    if (oldState.error != newState.error) changed.add(QueryProperty.error);
    if (oldState.status != newState.status) changed.add(QueryProperty.status);
    if (oldState.isStale != newState.isStale)
      changed.add(QueryProperty.isStale);
    if (oldState.isFetching != newState.isFetching)
      changed.add(QueryProperty.isFetching);
    if (oldState.version != newState.version)
      changed.add(QueryProperty.version);
    if (oldState.generation != newState.generation)
      changed.add(QueryProperty.generation);
    return changed;
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _listeners.clear();
    for (var p in QueryProperty.values) {
      _propertyListeners[p]!.clear();
    }
    for (var dep in _dependencies) {
      dep._downstream.remove(this);
    }
    _dependencies.clear();
    _downstream.clear();
    onDispose?.call();
  }
}

/// Reactive Dependency Graph Node with Lazy Evaluation, Automatic Tracking, and Suspense support.
class ComputedObserver<T> extends QueryObserver<T> {
  final T Function() compute;
  bool _isDirty = true;
  bool _isComputing = false;

  ComputedObserver({
    required super.scheduler,
    required this.compute,
    super.getGlobalTransaction,
  }) {
    _evaluate(isInitial: true);
  }

  @override
  QueryState<T> get value {
    if (_isDirty) _evaluate();
    return super.value;
  }

  void _markDirty() {
    if (_isDirty) return;
    _isDirty = true;
    _schedulePropagation(SchedulerLane.normal, null);
  }

  void _evaluate({bool isInitial = false}) {
    if (_isComputing) {
      throw StateError(
        '[ComputedObserver] Cycle detected during computation of $this',
      );
    }

    _isComputing = true;
    ReactiveContext.push(this);

    try {
      RuntimeTracer.trace('Computed', 'Evaluating', {'initial': isInitial});

      // Check dependencies for 'loading' status (Suspense logic)
      bool isAnyDependencyLoading = false;
      for (final dep in _dependencies) {
        if (dep.state.status == QueryStatus.loading) {
          isAnyDependencyLoading = true;
          break;
        }
      }

      if (isAnyDependencyLoading) {
        update(
          state.copyWith(
            status: QueryStatus.loading,
            version: isInitial ? 0 : state.version + 1,
          ),
          lane: isInitial ? SchedulerLane.sync : SchedulerLane.normal,
        );
        return;
      }

      final newData = compute();
      _isDirty = false;

      final newState = state.copyWith(
        data: newData,
        status: QueryStatus.success,
        version: isInitial ? 0 : state.version + 1,
      );

      update(
        newState,
        lane: isInitial ? SchedulerLane.sync : SchedulerLane.normal,
      );
    } catch (e) {
      update(
        state.copyWith(
          error: ApiFailure(message: e.toString()),
          status: QueryStatus.error,
          version: state.version + 1,
        ),
      );
    } finally {
      ReactiveContext.pop();
      _isComputing = false;
    }
  }

  @override
  void _performPropagation(SchedulerLane lane, int? transactionId) {
    if (_isDirty) _evaluate();
    super._performPropagation(lane, transactionId);
  }
}

class QueryRegistry {
  final Map<String, BaseQueryRecord<dynamic>> _records = {};
  final Map<String, Set<String>> _tagToKeys = {};
  final Set<String> _focusKeys = {};
  final Set<String> _reconnectKeys = {};
  final RuntimeScheduler scheduler = RuntimeScheduler();

  TransactionContext? _currentTransaction;
  IPersistenceStorage? persistence;

  QueryRegistry({this.persistence});

  void transaction(VoidCallback fn) {
    final tx = _currentTransaction ??= TransactionContext(
      scheduler.nextTransactionId(),
    );
    tx.depth++;

    RuntimeTracer.trace('Transaction', 'Start', {
      'id': tx.id,
      'depth': tx.depth,
    });

    try {
      fn();
    } finally {
      tx.depth--;
      if (tx.depth == 0) {
        final txToCommit = tx;

        RuntimeTracer.trace('Transaction', 'Commit', {'id': tx.id});

        for (final record in _records.values) {
          if (record.observer._pendingNotification) {
            record.observer._schedulePropagation(
              SchedulerLane.normal,
              txToCommit.id,
            );
          }
        }

        _currentTransaction = null;
      }
    }
  }

  QueryRecord<T> ensureQuery<T>(
    String key,
    QueryDescriptor<T> descriptor, {
    QueryOptions options = const QueryOptions(),
    FutureResult<T> Function(QueryRecord<T> record)? fetcher,
  }) {
    if (_records.containsKey(key)) return _records[key] as QueryRecord<T>;

    final observer = QueryObserver<T>(
      scheduler: scheduler,
      getGlobalTransaction: () => _currentTransaction,
      onDispose: () {
        _records.remove(key);
        _focusKeys.remove(key);
        _reconnectKeys.remove(key);
        for (var set in _tagToKeys.values) {
          set.remove(key);
        }
      },
      onUnsubscribe: () {
        final record = _records[key];
        if (record != null) {
          final rec = record as QueryRecord;
          rec.gcTimer?.cancel();
          rec.gcTimer = Timer(options.gcTime, () => rec.dispose());
        }
      },
      onSubscribe: () {
        final record = _records[key];
        if (record != null) (record as QueryRecord).gcTimer?.cancel();
      },
    );

    final record = QueryRecord<T>(
      key: key,
      observer: observer,
      descriptor: descriptor,
      options: options,
    );
    _records[key] = record;
    _registerTags(record, descriptor);

    if (persistence != null) {
      persistence!.get(key).then((data) {
        if (data != null) {
          observer.update(
            observer.state.copyWith(
              data: data as T,
              status: QueryStatus.success,
              isStale: true,
            ),
            lane: SchedulerLane.background,
          );
        }
      });
    }

    if (options.refetchOnFocus) _focusKeys.add(key);
    if (options.refetchOnReconnect) _reconnectKeys.add(key);

    if (options.refetchInterval != null && fetcher != null) {
      record.pollingTimer = Timer.periodic(options.refetchInterval!, (_) {
        if (!record.isLocked && record.observer.hasListener) fetcher(record);
      });
    }
    return record;
  }

  ComputedObserver<T> computed<T>(String key, T Function() compute) {
    if (_records.containsKey(key))
      return _records[key]!.observer as ComputedObserver<T>;

    final observer = ComputedObserver<T>(
      scheduler: scheduler,
      compute: compute,
      getGlobalTransaction: () => _currentTransaction,
    );

    final record = QueryRecord<T>(
      key: key,
      observer: observer,
      descriptor: QueryDescriptor<T>(
        endPoint: 'computed://$key',
        parser: (json) async => compute(),
      ),
    );
    _records[key] = record;
    return observer;
  }

  InfiniteQueryRecord<T, P> ensureInfinite<T, P>(
    String key,
    QueryDescriptor<List<T>> baseDescriptor, {
    QueryOptions options = const QueryOptions(),
  }) {
    if (_records.containsKey(key))
      return _records[key] as InfiniteQueryRecord<T, P>;

    final observer = QueryObserver<List<List<T>?>>(
      scheduler: scheduler,
      getGlobalTransaction: () => _currentTransaction,
      onDispose: () {
        _records.remove(key);
        _focusKeys.remove(key);
        _reconnectKeys.remove(key);
        for (var set in _tagToKeys.values) {
          set.remove(key);
        }
      },
      onUnsubscribe: () {
        final record = _records[key];
        if (record != null) {
          final rec = record as QueryRecord;
          rec.gcTimer?.cancel();
          rec.gcTimer = Timer(options.gcTime, () => rec.dispose());
        }
      },
      onSubscribe: () {
        final record = _records[key];
        if (record != null) (record as QueryRecord).gcTimer?.cancel();
      },
    );

    final record = InfiniteQueryRecord<T, P>(
      key: key,
      observer: observer,
      baseDescriptor: baseDescriptor,
      options: options,
    );
    _records[key] = record;
    _registerTags(record, baseDescriptor);
    if (options.refetchOnFocus) _focusKeys.add(key);
    if (options.refetchOnReconnect) _reconnectKeys.add(key);
    return record;
  }

  void _registerTags(
    BaseQueryRecord<dynamic> record,
    QueryDescriptor<dynamic> descriptor,
  ) {
    if (descriptor.config?.tags != null) {
      for (var tag in descriptor.config!.tags!) {
        _tagToKeys.putIfAbsent(tag, () => {}).add(record.key);
      }
    }
  }

  BaseQueryRecord<T>? get<T>(String key) =>
      _records[key] as BaseQueryRecord<T>?;

  void invalidateTags(
    List<String> tags,
    ICacheEngine cache,
    FutureResult<dynamic> Function(BaseQueryRecord<dynamic> record) refetcher,
  ) {
    transaction(() {
      for (var tag in tags) {
        final keys = _tagToKeys[tag] ?? {};
        for (var key in keys) {
          final record = _records[key];
          if (record != null) {
            cache.invalidate(key);
            final nextGen = record.observer.state.generation + 1;
            record.observer.update(
              record.observer.state.copyWith(
                isStale: true,
                generation: nextGen,
              ),
              lane: SchedulerLane.userBlocking,
            );
            if (record.observer.hasListener && !record.isLocked)
              refetcher(record);
          }
        }
      }
    });
  }
}

class FlutterLifecycleAdapter extends WidgetsBindingObserver
    implements ILifecycleAdapter {
  final _focusController = StreamController<bool>.broadcast();
  final _connectivityController = StreamController<bool>.broadcast();
  FlutterLifecycleAdapter() {
    WidgetsBinding.instance.addObserver(this);
  }
  @override
  Stream<bool> get focusStream => _focusController.stream;
  @override
  Stream<bool> get connectivityStream => _connectivityController.stream;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _focusController.add(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusController.close();
    _connectivityController.close();
  }
}

class QueryLifecycleManager {
  final QueryRegistry registry;
  final ILifecycleAdapter adapter;
  final FutureResult<dynamic> Function(BaseQueryRecord<dynamic> record)
  refetcher;
  StreamSubscription<bool>? _focusSub;
  StreamSubscription<bool>? _connSub;
  QueryLifecycleManager(this.registry, this.adapter, this.refetcher) {
    _focusSub = adapter.focusStream.listen((focused) {
      if (focused) {
        for (var key in List.from(registry._focusKeys)) {
          final record = registry._records[key];
          if (record != null &&
              !record.isLocked &&
              (record as QueryRecord).isStale) {
            refetcher(record);
          }
        }
      }
    });
    _connSub = adapter.connectivityStream.listen((connected) {
      if (connected) {
        for (var key in List.from(registry._reconnectKeys)) {
          final record = registry._records[key];
          if (record != null &&
              !record.isLocked &&
              (record as QueryRecord).isStale) {
            refetcher(record);
          }
        }
      }
    });
  }
  void dispose() {
    _focusSub?.cancel();
    _connSub?.cancel();
    adapter.dispose();
  }
}

class ExponentialBackoff {
  static Duration getDelay(int attempt, Duration baseDelay) {
    final random = Random();
    final jitter = random.nextDouble() * 0.5 + 0.75;
    final ms = (baseDelay.inMilliseconds * pow(2, attempt) * jitter).round();
    return Duration(milliseconds: ms);
  }
}

class RequestTracer {
  static void logEvent(
    String endPoint,
    RequestMethod method,
    String status,
    int latency, {
    int retries = 0,
  }) {
    if (kReleaseMode) return;
    if (kDebugMode) {
      print(
        '[Network Tracer] $method $endPoint | $status | ${latency}ms | Retries: $retries',
      );
    }
  }
}

class NetworkUtils {
  static String generateCacheKey(
    String endPoint,
    RequestMethod method, {
    Map<String, dynamic>? queryParameters,
    Object? body,
    Map<String, dynamic>? headers,
    QueryKey? queryKey,
  }) {
    if (queryKey != null) return queryKey.toString();
    final buffer = StringBuffer('${method.name}_$endPoint');
    if (queryParameters != null && queryParameters.isNotEmpty) {
      buffer.write('_Q${jsonEncode(SplayTreeMap.from(queryParameters))}');
    }
    if (body != null) buffer.write('_B${_hashBody(body)}');
    return buffer.toString();
  }

  static String _hashBody(Object body) {
    try {
      final json = jsonEncode(body);
      return json.length < 100
          ? json
          : sha1.convert(utf8.encode(json)).toString();
    } catch (_) {
      return body.hashCode.toString();
    }
  }
}

class LRUCacheEngine implements ICacheEngine {
  final int maxEntries;
  final _cache = <String, CacheEntry<dynamic>>{};
  final Map<String, Set<String>> _tagToKeys = {};
  final _invalidationController = StreamController<String>.broadcast();
  LRUCacheEngine({this.maxEntries = 100});
  @override
  Stream<String> get invalidationStream => _invalidationController.stream;
  @override
  T? get<T>(String key) {
    final entry = _cache.remove(key);
    if (entry == null) return null;
    if (entry.isExpired) {
      _removeTags(key, entry.tags);
      return null;
    }
    _cache[key] = entry;
    return entry.data as T;
  }

  @override
  CacheEntry<T>? getEntry<T>(String key) {
    final entry = _cache.remove(key);
    if (entry == null) return null;
    _cache[key] = entry;
    return entry as CacheEntry<T>;
  }

  @override
  void set<T>(
    String key,
    T data, {
    Duration duration = const Duration(minutes: 5),
    Duration staleDuration = const Duration(minutes: 2),
    List<String> tags = const [],
  }) {
    if (_cache.containsKey(key)) _removeTags(key, _cache.remove(key)!.tags);
    if (_cache.length >= maxEntries) {
      final oldestKey = _cache.keys.first;
      _removeTags(oldestKey, _cache.remove(oldestKey)!.tags);
    }
    _cache[key] = CacheEntry<T>(
      data: data,
      createdAt: DateTime.now(),
      expiry: DateTime.now().add(duration),
      staleAt: DateTime.now().add(staleDuration),
      tags: tags,
    );
    for (var tag in tags) {
      _tagToKeys.putIfAbsent(tag, () => {}).add(key);
    }
  }

  @override
  void invalidate(String key) {
    final entry = _cache[key];
    if (entry != null) {
      _cache[key] = entry.copyWith(
        staleAt: DateTime.now().subtract(const Duration(seconds: 1)),
      );
      _invalidationController.add(key);
    }
  }

  @override
  void evict(String key) {
    final entry = _cache.remove(key);
    if (entry != null) {
      _removeTags(key, entry.tags);
      _invalidationController.add(key);
    }
  }

  @override
  void invalidateByTag(String tag) {
    final keys = _tagToKeys[tag];
    if (keys != null) {
      for (var key in keys) {
        invalidate(key);
      }
    }
  }

  void _removeTags(String key, List<String> tags) {
    for (var tag in tags) {
      _tagToKeys[tag]?.remove(key);
      if (_tagToKeys[tag]?.isEmpty ?? false) _tagToKeys.remove(tag);
    }
  }

  @override
  void clear() {
    _cache.clear();
    _tagToKeys.clear();
    _invalidationController.add('*');
  }
}

class RequestDeduplicator implements IRequestDeduplicator {
  final Map<String, Future<dynamic>> _inFlightRequests = {};
  @override
  Future<T> joinOrCreate<T>(
    String key,
    Future<T> Function() requestBuilder,
  ) async {
    if (_inFlightRequests.containsKey(key))
      return await _inFlightRequests[key] as T;
    final requestFuture = requestBuilder();
    _inFlightRequests[key] = requestFuture;
    try {
      return await requestFuture;
    } finally {
      _inFlightRequests.remove(key);
    }
  }
}

class CancellationManager {
  final Map<String, Set<CancelToken>> _groups = {};
  CancelToken register(String? groupId, CancelToken? providedToken) {
    final token = providedToken ?? CancelToken();
    if (groupId != null) _groups.putIfAbsent(groupId, () => {}).add(token);
    return token;
  }

  void unregister(String? groupId, CancelToken token) {
    if (groupId != null) {
      _groups[groupId]?.remove(token);
      if (_groups[groupId]?.isEmpty ?? false) _groups.remove(groupId);
    }
  }

  void cancelGroup(String groupId, {String? reason}) {
    final tokens = _groups.remove(groupId);
    if (tokens != null) {
      for (var token in tokens) {
        if (!token.isCancelled) token.cancel(reason);
      }
    }
  }
}

class MultipartBuilder {
  static Future<FormData?> build(RequestConfig<dynamic>? config) async {
    if (config?.files == null || config!.files!.isEmpty)
      return config?.formData;
    final formData = config.formData ?? FormData();
    for (final (index, file) in config.files!.indexed) {
      final mimeType = lookupMimeType(file.path) ?? 'application/octet-stream';
      final typeSplit = mimeType.split('/');
      formData.files.add(
        MapEntry(
          'file$index',
          await MultipartFile.fromFile(
            file.path,
            filename: path.basename(file.path),
            contentType: MediaType(typeSplit[0], typeSplit[1]),
          ),
        ),
      );
    }
    return formData;
  }
}

class CacheEntry<T> {
  final T data;
  final DateTime createdAt;
  final DateTime expiry;
  final DateTime staleAt;
  final List<String> tags;
  CacheEntry({
    required this.data,
    required this.createdAt,
    required this.expiry,
    required this.staleAt,
    this.tags = const [],
  });
  bool get isExpired => DateTime.now().isAfter(expiry);
  bool get isStale => DateTime.now().isAfter(staleAt);
  CacheEntry<T> copyWith({DateTime? staleAt}) => CacheEntry<T>(
    data: data,
    createdAt: createdAt,
    expiry: expiry,
    staleAt: staleAt ?? this.staleAt,
    tags: tags,
  );
}
