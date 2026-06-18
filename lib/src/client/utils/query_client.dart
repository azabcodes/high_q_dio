import 'dart:async';

import 'package:uuid/uuid.dart';

import '../../high_q_dio_exports.dart';

class QueryClient {
  final QueryEngine _queryEngine;
  final InfiniteQueryEngine _infiniteQueryEngine;
  final MutationEngine _mutationEngine;
  final QueryRegistry _registry;
  late final QueryLifecycleManager _lifecycleManager;

  QueryClient({
    required QueryEngine queryEngine,
    required MutationEngine mutationEngine,
    required QueryRegistry registry,
    required ILifecycleAdapter lifecycleAdapter,
  }) : _queryEngine = queryEngine,
       _mutationEngine = mutationEngine,
       _registry = registry,
       _infiniteQueryEngine = InfiniteQueryEngine(queryEngine) {
    _lifecycleManager = QueryLifecycleManager(_registry, lifecycleAdapter, (
      record,
    ) {
      // Real refetch orchestration
      return _queryEngine.query(
        endPoint: record.descriptor.endPoint,
        parser: record.descriptor.parser,
        requestId: const Uuid().v4(),
        config: record.descriptor.config,
        options: record.options,
      );
    });
  }

  FutureResult<T> query<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
    QueryOptions options = const QueryOptions(),
  }) {
    return _queryEngine.query<T>(
      endPoint: endPoint,
      parser: parser,
      requestId: const Uuid().v4(),
      config: config,
      options: options,
    );
  }

  FutureResult<List<T>> fetchInfiniteQuery<T, P>({
    required String endPoint,
    required Parser<List<T>> parser,
    required P pageParam,
    RequestConfig<List<T>>? config,
    QueryOptions options = const QueryOptions(),
  }) {
    return _infiniteQueryEngine.fetchPage<T, P>(
      endPoint: endPoint,
      parser: parser,
      pageParam: pageParam,
      requestId: const Uuid().v4(),
      config: config,
      options: options,
    );
  }

  InfiniteQueryState<T, P>? getInfiniteQueryState<T, P>(QueryKey key) {
    return _infiniteQueryEngine.getState<T, P>(key.toString());
  }

  FutureResult<T> mutate<T, V, S>({
    required String endPoint,
    required RequestMethod method,
    required Parser<T> parser,
    required V variables,
    MutationOptions<T, V, S>? options,
    RequestConfig<T>? config,
  }) {
    return _mutationEngine.mutate<T, V, S>(
      endPoint: endPoint,
      method: method,
      parser: parser,
      variables: variables,
      options: options,
      requestId: const Uuid().v4(),
      config: config,
    );
  }

  Stream<QueryState<T>> watchQuery<T>(QueryKey key) {
    final record = _registry.get<T>(key.toString());
    if (record == null) return const Stream.empty();
    return record.observer.stream.map((frame) => frame.state);
  }

  Stream<InfiniteQueryState<T, P>> watchInfiniteQuery<T, P>(QueryKey key) {
    final record = _registry.get<List<List<T>?>>(key.toString());
    if (record == null || record is! InfiniteQueryRecord<T, P>) {
      return const Stream.empty();
    }
    return (record).observer.stream.map((frame) {
      return (record).infiniteState.copyWith(base: frame.state);
    });
  }

  void invalidateQueries(List<String> tags) {
    if (tags.contains('*')) {
      _queryEngine.cacheEngine.clear();
    } else {
      _registry.invalidateTags(tags, _queryEngine.cacheEngine, (record) {
        return _queryEngine.query(
          endPoint: record.descriptor.endPoint,
          parser: record.descriptor.parser,
          requestId: const Uuid().v4(),
          config: record.descriptor.config,
          options: record.options,
        );
      });
    }
  }

  void refetchQueries(List<String> tags) {
    for (final _ in tags) {
      // In a real lib, we'd find all keys for tag and trigger refetch
    }
  }

  void clearAll() {
    _queryEngine.cacheEngine.clear();
  }

  void dispose() {
    _lifecycleManager.dispose();
  }
}
