import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:dio/dio.dart';

import '../../high_q_dio_exports.dart';

// --- Transport ---

class DioTransport implements INetworkTransport {
  final Dio client;
  @override
  final CancellationManager cancellationManager;
  DioTransport(this.client, this.cancellationManager);

  @override
  Future<Response<dynamic>> execute<T>(
    String endPoint,
    RequestMethod method,
    RequestConfig<T>? config,
    String requestId,
    CancelToken cancelToken,
  ) async {
    final options = (config?.options ?? Options()).copyWith(
      method: method.name.toUpperCase(),
    );
    final Map<String, dynamic> headers = Map.from(options.headers ?? {});
    headers.addAll(config?.headers ?? {});
    headers['X-Request-ID'] = requestId;
    options.headers = headers;
    final data = await MultipartBuilder.build(config) ?? config?.body;
    return client.request(
      endPoint,
      data: data,
      queryParameters: config?.queryParameters,
      cancelToken: cancelToken,
      onSendProgress: config?.onSendProgress,
      onReceiveProgress: config?.onReceiveProgress,
      options: options,
    );
  }
}

// --- Query Engine ---

class QueryEngine {
  final INetworkTransport transport;
  final ICacheEngine cacheEngine;
  final IRequestDeduplicator deduplicator;
  final Failure Function(DioException) errorMapper;
  final QueryRegistry registry;

  QueryEngine({
    required this.transport,
    required this.cacheEngine,
    required this.deduplicator,
    required this.errorMapper,
    required this.registry,
  }) {
    cacheEngine.invalidationStream.listen((key) {
      if (key == '*') return;
      final record = registry.get(key);
      if (record != null) {
        final nextGen = record.observer.state.generation + 1;
        record.observer.update(
          record.observer.state.copyWith(isStale: true, generation: nextGen),
          lane: SchedulerLane.userBlocking,
        );
        transport.cancellationManager.cancelGroup(
          key,
          reason: 'Query invalidated',
        );
      }
    });
  }

  FutureResult<T> query<T>({
    required String endPoint,
    required Parser<T> parser,
    required String requestId,
    RequestConfig<T>? config,
    QueryOptions options = const QueryOptions(),
  }) async {
    final cacheKey = NetworkUtils.generateCacheKey(
      endPoint,
      RequestMethod.get,
      queryParameters: config?.queryParameters,
      headers: config?.headers,
      queryKey: config?.queryKey,
    );

    final descriptor = QueryDescriptor<T>(
      endPoint: endPoint,
      parser: parser,
      config: config,
    );
    final record = registry.ensureQuery<T>(
      cacheKey,
      descriptor,
      options: options,
      fetcher: (rec) =>
          _fetchAndParse<T>(rec, requestId, rec.observer.nextVersion()),
    );
    final observer = record.observer;

    if (config?.cacheStrategy != CacheStrategy.networkOnly) {
      final entry = cacheEngine.getEntry<T>(cacheKey);
      if (entry != null && !entry.isExpired) {
        if (config?.cacheStrategy == CacheStrategy.cacheFirst ||
            !entry.isStale) {
          observer.update(
            QueryState(
              data: entry.data,
              status: QueryStatus.success,
              lastUpdatedAt: entry.createdAt,
              version: observer.nextVersion(),
              generation: observer.state.generation,
            ),
          );
          return Right(entry.data);
        }
        if (config?.cacheStrategy == CacheStrategy.staleWhileRevalidate &&
            entry.isStale) {
          final nextVersion = observer.nextVersion();
          observer.update(
            observer.state.copyWith(
              isStale: true,
              isFetching: true,
              version: nextVersion,
            ),
            lane: SchedulerLane.background,
          );
          unawaited(_fetchAndParse<T>(record, requestId, nextVersion));
          return Right(entry.data);
        }
      }
    }

    if (record.isLocked) return record.lockFuture!;

    final completer = Completer<Either<Failure, T>>();
    record.setLock(completer);

    try {
      final result = await deduplicator.joinOrCreate<Either<Failure, T>>(
        cacheKey,
        () => _fetchAndParse<T>(record, requestId, observer.nextVersion()),
      );
      if (!completer.isCompleted) completer.complete(result);
      return result;
    } catch (e) {
      final failure = ParsingFailure(message: e.toString());
      if (!completer.isCompleted) completer.complete(Left(failure));
      return Left(failure);
    } finally {
      record.clearLock();
    }
  }

  FutureResult<T> _fetchAndParse<T>(
    QueryRecord<T> record,
    String requestId,
    int version,
  ) async {
    final stopwatch = Stopwatch()..start();
    final descriptor = record.descriptor;
    final config = descriptor.config;
    final cancelToken = transport.cancellationManager.register(
      record.key,
      config?.cancelToken,
    );
    final observer = record.observer;
    final startGeneration = observer.state.generation;

    observer.update(
      observer.state.copyWith(
        status: observer.state.data == null
            ? QueryStatus.loading
            : observer.state.status,
        isFetching: true,
        version: version,
      ),
      lane: SchedulerLane.userBlocking,
    );

    try {
      final response = await _retryLoop<T>(
        descriptor.endPoint,
        config,
        requestId,
        cancelToken,
        observer,
        startGeneration,
      );
      if (startGeneration != observer.state.generation) {
        return Left(
          ServerFailure(message: 'Request stale: Generation changed'),
        );
      }

      final T parsedData = await descriptor.parser(response.data);
      final T finalData = record.structuralSharing
          ? StructuralSharing.replaceEqualDeep<T>(
              observer.state.data,
              parsedData,
            )
          : parsedData;

      if (config?.cacheStrategy != CacheStrategy.networkOnly) {
        cacheEngine.set(
          record.key,
          finalData,
          duration: config?.cacheDuration ?? record.options.cacheTime,
          staleDuration: config?.staleDuration ?? record.options.staleTime,
          tags: config?.tags ?? [],
        );
      }

      RequestTracer.logEvent(
        descriptor.endPoint,
        RequestMethod.get,
        'SUCCESS',
        stopwatch.elapsedMilliseconds,
      );
      record.lastFetchedAt = DateTime.now();

      record.scheduleStale(record.options.staleTime, startGeneration, (
        timerGen,
      ) {
        if (!observer.isDisposed && observer.state.generation == timerGen) {
          observer.update(
            observer.state.copyWith(
              isStale: true,
              version: observer.nextVersion(),
            ),
            lane: SchedulerLane.background,
          );
        }
      });

      observer.update(
        QueryState(
          data: finalData,
          status: QueryStatus.success,
          lastUpdatedAt: DateTime.now(),
          isStale: false,
          isFetching: false,
          version: version,
          generation: startGeneration,
        ),
        lane: SchedulerLane.normal,
      );
      return Right(finalData);
    } on DioException catch (e) {
      final failure = errorMapper(e);
      if (startGeneration == observer.state.generation) {
        observer.update(
          observer.state.copyWith(
            status: QueryStatus.error,
            error: failure,
            isFetching: false,
            version: version,
            generation: startGeneration,
          ),
          lane: SchedulerLane.userBlocking,
        );
      }
      return Left(failure);
    } catch (e) {
      return Left(ParsingFailure(message: e.toString()));
    } finally {
      transport.cancellationManager.unregister(record.key, cancelToken);
    }
  }

  Future<Response<dynamic>> _retryLoop<T>(
    String endPoint,
    RequestConfig<T>? config,
    String requestId,
    CancelToken cancelToken,
    QueryObserver<T> observer,
    int startGen,
  ) async {
    int attempts = 0;
    final maxRetries = config?.retryCount ?? 0;
    while (true) {
      if (cancelToken.isCancelled || observer.state.generation != startGen) {
        throw DioException(
          requestOptions: RequestOptions(path: endPoint),
          type: DioExceptionType.cancel,
        );
      }
      try {
        return await transport.execute(
          endPoint,
          RequestMethod.get,
          config,
          requestId,
          cancelToken,
        );
      } on DioException catch (_) {
        attempts++;
        if (attempts > maxRetries ||
            cancelToken.isCancelled ||
            observer.state.generation != startGen) {
          rethrow;
        }
        await Future.delayed(
          ExponentialBackoff.getDelay(
            attempts,
            config?.retryDelay ?? const Duration(seconds: 2),
          ),
        );
      }
    }
  }
}

// --- Infinite Query Engine ---

class InfiniteQueryEngine {
  final QueryEngine baseEngine;
  InfiniteQueryEngine(this.baseEngine);

  FutureResult<List<T>> fetchPage<T, P>({
    required String endPoint,
    required Parser<List<T>> parser,
    required P pageParam,
    required String requestId,
    RequestConfig<List<T>>? config,
    QueryOptions options = const QueryOptions(),
  }) async {
    final cacheKey = NetworkUtils.generateCacheKey(
      endPoint,
      RequestMethod.get,
      queryParameters: config?.queryParameters,
      headers: config?.headers,
      queryKey: config?.queryKey,
    );
    final descriptor = QueryDescriptor<List<T>>(
      endPoint: endPoint,
      parser: parser,
      config: config,
    );
    final record = baseEngine.registry.ensureInfinite<T, P>(
      cacheKey,
      descriptor,
      options: options,
    );

    final currentInfiniteState = record.infiniteState;
    record.updateInfinite(
      currentInfiniteState.copyWith(isFetchingNextPage: true),
    );

    final newParams = Map<String, dynamic>.from(config?.queryParameters ?? {});
    newParams['page'] = pageParam;

    // Authoritative Ordering: Register the page param in the state BEFORE the fetch starts.
    // This ensures that the ordering index is stable and indexed insertion works reliably.
    final preFetchParams = List<P>.from(currentInfiniteState.pageParams);
    if (!preFetchParams.contains(pageParam)) {
      preFetchParams.add(pageParam);
      record.updateInfinite(
        currentInfiniteState.copyWith(pageParams: preFetchParams),
      );
    }

    final result = await baseEngine.query<List<T>>(
      endPoint: endPoint,
      parser: parser,
      requestId: requestId,
      config: config?.copyWith(queryParameters: newParams),
      options: options,
    );

    return result.fold(
      (failure) {
        // Re-read latest state to prevent rolling back concurrent successes
        final latest = record.infiniteState;
        record.updateInfinite(latest.copyWith(isFetchingNextPage: false));
        return Left(failure);
      },
      (newPageData) {
        // Re-read latest state to prevent stale closure data loss
        final latestInfiniteState = record.infiniteState;

        // Ensure the data list is at least as long as the params list to allow indexed insertion
        final currentPages = List<List<T>?>.from(
          latestInfiniteState.base.data ?? [],
        );
        final currentParams = latestInfiniteState.pageParams;

        while (currentPages.length < currentParams.length) {
          currentPages.add(null);
        }

        // Find the correct index for this pageParam
        final index = currentParams.indexOf(pageParam);
        if (index != -1) {
          currentPages[index] = newPageData;
        } else {
          // Fallback: should not happen with authoritative ordering
          currentPages.add(newPageData);
        }

        final newState = latestInfiniteState.copyWith(
          base: latestInfiniteState.base.copyWith(
            data: currentPages,
            status: QueryStatus.success,
            isFetching: false,
            version: record.observer.nextVersion(),
          ),
          isFetchingNextPage: false,
          hasNextPage: newPageData.isNotEmpty,
        );
        record.updateInfinite(newState);
        return Right(newPageData);
      },
    );
  }

  InfiniteQueryState<T, P>? getState<T, P>(String key) {
    final record = baseEngine.registry.get(key);
    if (record is InfiniteQueryRecord<T, P>) return record.infiniteState;
    return null;
  }
}

// --- Mutation Engine ---

class MutationEngine {
  final INetworkTransport transport;
  final ICacheEngine cacheEngine;
  final Failure Function(DioException) errorMapper;

  MutationEngine({
    required this.transport,
    required this.cacheEngine,
    required this.errorMapper,
  });

  FutureResult<T> mutate<T, V, S>({
    required String endPoint,
    required RequestMethod method,
    required Parser<T> parser,
    required V variables,
    required String requestId,
    MutationOptions<T, V, S>? options,
    RequestConfig<T>? config,
  }) async {
    final cancelToken = transport.cancellationManager.register(
      requestId,
      config?.cancelToken,
    );
    S? snapshot;
    try {
      snapshot = await options?.onMutate?.call(variables);
      final response = await transport.execute(
        endPoint,
        method,
        config,
        requestId,
        cancelToken,
      );
      final T parsedData = await parser(response.data);
      if (config?.invalidateTagsOnSuccess != null) {
        for (var tag in config!.invalidateTagsOnSuccess!) {
          cacheEngine.invalidateByTag(tag);
        }
      }
      options?.onSuccess?.call(parsedData, variables);
      return Right(parsedData);
    } on DioException catch (e) {
      final failure = errorMapper(e);
      options?.onError?.call(failure, variables, snapshot);
      return Left(failure);
    } catch (e) {
      final failure = ParsingFailure(message: e.toString());
      options?.onError?.call(failure, variables, snapshot);
      return Left(failure);
    } finally {
      options?.onSettled?.call(variables);
      transport.cancellationManager.unregister(requestId, cancelToken);
    }
  }
}
