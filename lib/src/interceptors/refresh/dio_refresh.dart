import 'dart:async';

import '../../high_q_dio_exports.dart';

class DioRefreshInterceptor extends Interceptor {
  final Dio dio;
  final RefreshCoordinator coordinator;
  final DioRefreshConfig config;
  final ShouldRefreshCallback? shouldRefresh;
  final AuthHeaderProvider authHeaderProvider;
  final SessionExpiredDecider isSessionExpired;
  final ShouldRefreshAheadCallback? shouldRefreshAhead;
  final RetryStrategy retryStrategy;
  final RetryExecutor retryExecutor;
  final DioRefreshObserver? observer;

  bool _disposed = false;
  final Map<String, Future<Response<dynamic>>> _inflightRetries = {};

  /// Returns the current telemetry metrics collected during runtime.
  RefreshMetrics get metrics => coordinator.metrics;

  /// Releases all internal resources. After calling, the interceptor
  /// will pass through all requests without modification.
  void dispose() {
    _disposed = true;
    coordinator.cancelActiveRefresh();
    coordinator.dispose();
  }

  /// Primary constructor injecting unified [DioRefreshConfig] configuration settings.
  DioRefreshInterceptor({required this.dio, required this.config})
    : coordinator = RefreshCoordinator(
        tokenManager: config.tokenManager,
        onRefresh: config.onRefresh,
        refreshTimeout: config.refreshTimeout,
        cooldownDuration: config.cooldownDuration,
        tripCircuitBreakerDecider: config.tripCircuitBreakerDecider,
        observer: config.observer,
        clock: config.clock,
      ),
      shouldRefresh = config.shouldRefresh,
      authHeaderProvider = config.authHeaderProvider,
      isSessionExpired =
          config.sessionExpiredDecider ?? _defaultSessionExpiredDecider,
      shouldRefreshAhead = config.shouldRefreshAhead,
      retryStrategy =
          config.retryStrategy ??
          DefaultRetryStrategy(
            maxRetries: config.maxRetries,
            shouldRetryRequest:
                config.shouldRetryRequest ?? _defaultShouldRetryRequest,
          ),
      retryExecutor = config.retryExecutor ?? const DefaultRetryExecutor(),
      observer = config.observer;

  // Constructor overload facilitating seamless backwards compatibility via constructor delegation
  DioRefreshInterceptor.withCallback({
    required Dio dio,
    required TokenManager tokenManager,
    required OnRefreshCallback onRefresh,
    required ShouldRefreshCallback shouldRefresh,
    required TokenHeaderCallback authHeader,
    SessionExpiredDecider? sessionExpiredDecider,
    ShouldRetryRequest? shouldRetryRequest,
    Duration refreshTimeout = const Duration(seconds: 20),
    int maxRetries = 1,
  }) : this(
         dio: dio,
         config: DioRefreshConfig(
           tokenManager: tokenManager,
           onRefresh: onRefresh,
           shouldRefresh: shouldRefresh,
           authHeaderProvider: DefaultAuthHeaderProvider(authHeader),
           sessionExpiredDecider: sessionExpiredDecider,
           shouldRetryRequest: shouldRetryRequest,
           refreshTimeout: refreshTimeout,
           maxRetries: maxRetries,
         ),
       );

  static bool _defaultSessionExpiredDecider(DioException err) {
    final statusCode = err.response?.statusCode;
    return statusCode == 400 || statusCode == 401 || statusCode == 403;
  }

  static bool _defaultShouldRetryRequest(RequestOptions request) {
    // Only retry safe idempotent methods by default (excluding PATCH which is not strictly idempotent by standard specs)
    final method = request.method.toUpperCase();
    return method == 'GET' ||
        method == 'PUT' ||
        method == 'DELETE' ||
        method == 'HEAD' ||
        method == 'OPTIONS';
  }

  /// Safely executes observer notifications to safeguard pipeline transport errors.
  void _safeNotify(void Function() notification) {
    try {
      notification();
    } catch (_) {
      // Safely silent telemetry callbacks to avoid network execution disruption
    }
  }

  /// Cleans up null keys/values and optionally removes content-length in a highly efficient single pass.
  Map<String, dynamic> _sanitizeHeaders(
    Map<String, dynamic> headers, {
    bool removeContentLength = false,
  }) {
    return {...headers}..removeWhere((k, v) {
      if (v == null) return true;
      if (removeContentLength && k.toString().toLowerCase() == 'content-length')
        return true;
      return false;
    });
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (_disposed) {
      handler.next(options);
      return;
    }

    // 1. Guard against refresh loop, skip option, or auth-less (public) requests
    if (options.skipRefresh || options.disableAuth) {
      handler.next(options);
      return;
    }

    try {
      // 2. Wait for any concurrent active token refresh to finish or execute proactive check
      if (coordinator.isRefreshing) {
        await coordinator.checkForRefreshToken();
      } else {
        // Proactive refresh ahead check with try-catch guard to prevent unhandled failures
        // Only execute if this is not already a retried request and an access token exists to check
        final hasAccessToken = coordinator.tokenManager.hasAccessToken;

        bool shouldProactivelyRefresh = false;
        try {
          shouldProactivelyRefresh =
              hasAccessToken &&
              ((await shouldRefreshAhead?.call(
                    coordinator.tokenManager.tokenStore,
                  )) ==
                  true);
        } catch (_) {
          shouldProactivelyRefresh = false;
        }

        if (!options.fromRetry && shouldProactivelyRefresh == true) {
          await coordinator.performTokenRefresh(dio, RefreshReason.proactive);
        }
      }

      // 3. Immutably attach the fresh auth header (cleaning up null keys/values in a single pass)
      final header = authHeaderProvider.getHeaders(
        coordinator.tokenManager.tokenStore,
      );
      final mergedHeaders = _sanitizeHeaders({...options.headers, ...header});
      final newOptions = options.copyWith(headers: mergedHeaders);

      handler.next(newOptions);
    } catch (e) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: e,
          type: DioExceptionType.unknown,
        ),
      );
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (_disposed) {
      handler.next(err);
      return;
    }

    final request = err.requestOptions;
    final response = err.response;
    final retryCount = request.retryCount;

    // Evaluate the RetryDisposition
    RetryDisposition disposition = RetryDisposition.fail;
    try {
      if (config.retryClassifier != null) {
        disposition = config.retryClassifier!(response, err);
      } else {
        final shouldAttemptRefresh =
            config.shouldRefresh?.call(response) ?? false;
        disposition = shouldAttemptRefresh
            ? RetryDisposition.refreshAndRetry
            : RetryDisposition.fail;
      }
    } catch (_) {
      disposition = RetryDisposition.fail;
    }

    if (disposition == RetryDisposition.logout) {
      await coordinator.tokenManager.clear();
      handler.next(err);
      return;
    }

    if (disposition == RetryDisposition.throttle) {
      _safeNotify(
        () => observer?.onRefreshThrottled(
          RefreshCooldownException(
            originalError: err,
            retryAfter: config.cooldownDuration,
          ),
        ),
      );
      handler.reject(
        DioException(
          requestOptions: request,
          error: RefreshCooldownException(
            originalError: err,
            retryAfter: config.cooldownDuration,
          ),
          type: DioExceptionType.unknown,
        ),
      );
      return;
    }

    final retryContext = RetryContext(
      request: request,
      error: err,
      retryCount: retryCount,
    );

    // Check if we should retry the request using pluggable RetryStrategy
    if (request.skipRefresh ||
        request.disableAuth ||
        !retryStrategy.shouldRetry(retryContext)) {
      handler.next(err);
      return;
    }

    if (disposition == RetryDisposition.refreshAndRetry) {
      if (!coordinator.tokenManager.hasRefreshToken) {
        handler.next(err);
        return;
      }
    } else if (disposition == RetryDisposition.retryOnly) {
      // Continue to retry without checking or performing refresh
    } else {
      handler.next(err);
      return;
    }

    // 6. DX Assertion: Verify FormData/Stream request has supplied a recreateData callback to prevent consumed stream crashes
    assert(
      (request.data is! FormData && request.data is! Stream) ||
          request.recreateDataFactory != null,
      'FormData and Stream retries require providing the recreateData callback in request.extra to avoid consumed stream exceptions.',
    );

    try {
      // Apply backoff delay if specified by retry strategy
      final delay = retryStrategy.getRetryDelay(retryContext);
      if (delay > Duration.zero) {
        final cancelToken = request.cancelToken;
        if (cancelToken != null) {
          if (cancelToken.isCancelled) {
            throw DioException(
              requestOptions: request,
              type: DioExceptionType.cancel,
              error: 'Request cancelled during retry backoff',
            );
          }

          final delayCompleter = Completer<void>();
          final timer = Timer(delay, () {
            if (!delayCompleter.isCompleted) {
              delayCompleter.complete();
            }
          });

          unawaited(
            cancelToken.whenCancel.then((_) {
              if (!delayCompleter.isCompleted) {
                timer.cancel();
                delayCompleter.completeError(
                  DioException(
                    requestOptions: request,
                    type: DioExceptionType.cancel,
                    error: 'Request cancelled during retry backoff',
                  ),
                );
              }
            }),
          );

          await delayCompleter.future;
        } else {
          await Future<void>.delayed(delay);
        }
      }

      // 7. Perform / await refresh token request via the coordinator if required
      if (disposition == RetryDisposition.refreshAndRetry) {
        await coordinator.performTokenRefresh(dio, RefreshReason.reactive);
      }

      // 8. Check if request was cancelled while waiting for refresh
      if (request.cancelToken?.isCancelled == true) {
        handler.reject(
          DioException(
            requestOptions: request,
            type: DioExceptionType.cancel,
            error: 'Request cancelled during token refresh',
          ),
        );
        return;
      }

      // 9. Recreate request body asynchronously if recreateData callback is provided (FormData / Stream fix)
      final recreateData = request.recreateDataFactory;
      final dynamic requestData = recreateData != null
          ? await recreateData()
          : request.data;

      // 10. Immutably update options and proceed with a retry (cleaning null headers and content-length in a single pass)
      final header = authHeaderProvider.getHeaders(
        coordinator.tokenManager.tokenStore,
      );
      final mergedHeaders = _sanitizeHeaders({
        ...request.headers,
        ...header,
      }, removeContentLength: true);

      final retryOptions = request.copyWith(
        data: requestData,
        headers: mergedHeaders,
        extra: {
          ...request.extra,
          DioRefreshKeys.retryCount: retryCount + 1,
          DioRefreshKeys.fromRetry:
              true, // Let other interceptors optimize retry path
        },
      );

      // Trigger telemetry observer hook safely
      coordinator.metrics.incrementRetries();
      _safeNotify(() => observer?.onRetry(retryOptions, retryCount + 1));

      final dedupeKey = config.requestDeduplicationKey?.call(retryOptions);
      final Response<dynamic> retryResponse;

      if (dedupeKey != null) {
        Future<Response<dynamic>>? pendingRetry = _inflightRetries[dedupeKey];
        if (pendingRetry != null) {
          // A duplicate retry request is already executing! Await and reuse its response!
          retryResponse = await pendingRetry;
        } else {
          // Create the execution future
          final executionCompleter = Completer<Response<dynamic>>();
          _inflightRetries[dedupeKey] = executionCompleter.future;

          try {
            final response = await retryExecutor.executeRetry(
              dio,
              retryOptions,
            );
            executionCompleter.complete(response);
            retryResponse = response;
          } catch (e, st) {
            executionCompleter.completeError(e, st);
            rethrow;
          } finally {
            _inflightRetries.remove(dedupeKey);
          }
        }
      } else {
        retryResponse = await retryExecutor.executeRetry(dio, retryOptions);
      }

      handler.resolve(retryResponse);
    } catch (refreshError, st) {
      // 11. Map exceptions to always carry original requestOptions, ensuring telemetry and loggers remain consistent
      final DioException errorToPropagate;

      if (refreshError is DioException) {
        if (refreshError.type == DioExceptionType.cancel ||
            refreshError.error is RefreshCancelledException) {
          // Propagate cancel cleanly without clearing storage
          handler.reject(refreshError);
          return;
        }

        errorToPropagate = DioException(
          requestOptions: request,
          response: refreshError.response,
          type: refreshError.type,
          error: refreshError.error,
          message: refreshError.message,
          stackTrace: refreshError.stackTrace,
        );
      } else if (refreshError is RefreshTimeoutException) {
        // Specialize timeout mapping with correctly composed options containing POST method for telemetry tracing accuracy
        final composedRequestOptions = RequestOptions(
          path: '/refresh',
          method: 'POST',
          baseUrl: dio.options.baseUrl,
          connectTimeout: dio.options.connectTimeout,
          sendTimeout: dio.options.sendTimeout,
          receiveTimeout: dio.options.receiveTimeout,
        );

        errorToPropagate = DioException(
          requestOptions: composedRequestOptions,
          type: DioExceptionType.connectionTimeout,
          error: refreshError,
          message: refreshError.message,
          stackTrace: st,
        );
      } else {
        errorToPropagate = DioException(
          requestOptions: request,
          error: refreshError,
          type: DioExceptionType.unknown,
          stackTrace: st,
        );
      }

      // 12. On genuine session expiration, clear credentials
      if (isSessionExpired(errorToPropagate)) {
        await coordinator.tokenManager.clear();
      }

      handler.next(errorToPropagate);
    }
  }
}

class RefreshCoordinator {
  final TokenManager tokenManager;
  final OnRefreshCallback onRefresh;
  final Duration refreshTimeout;
  final Duration cooldownDuration;
  final TripCircuitBreakerDecider tripCircuitBreakerDecider;
  final DioRefreshObserver? observer;
  final Clock _clock;
  final RefreshMetrics metrics = RefreshMetrics();

  RefreshCoordinator({
    required this.tokenManager,
    required this.onRefresh,
    this.refreshTimeout = const Duration(seconds: 20),
    this.cooldownDuration = const Duration(seconds: 5),
    TripCircuitBreakerDecider? tripCircuitBreakerDecider,
    this.observer,
    Clock? clock,
  }) : tripCircuitBreakerDecider =
           tripCircuitBreakerDecider ?? _defaultTripCircuitBreakerDecider,
       _clock = clock ?? defaultClock;

  /// The active future representing the ongoing token refresh process.
  Future<void>? _refreshFuture;

  /// Cancel token used to abort active refresh calls if a logout occurs.
  CancelToken? _refreshCancelToken;

  /// Timestamp representing the last encountered token refresh request failure.
  DateTime? _lastRefreshFailureAt;

  /// Cached representation of the last token refresh exception thrown.
  Object? _lastRefreshFailure;

  /// Flag indicating whether a single-trial probe is actively running during halfOpen state.
  bool _isProbing = false;

  /// Broadcast controller emitting status changes of the coordinator.
  final _statusController = StreamController<RefreshStatus>.broadcast();

  /// Exposes a stream of [RefreshStatus] updates for UI or logger telemetry.
  Stream<RefreshStatus> get statusStream => _statusController.stream;

  /// The current state of the refresh coordinator.
  RefreshStatus _status = RefreshStatus.idle;

  /// Keeps track of the last circuit breaker state to dispatch transition changes.
  CircuitState _lastNotifiedCircuitState = CircuitState.closed;

  /// Returns the current [RefreshStatus] synchronously.
  RefreshStatus get status => _status;

  /// Exposes whether a token refresh operation is actively running.
  bool get isRefreshing => status == RefreshStatus.refreshing;

  /// Dynamic getter calculating the active circuit state based on failure timestamp.
  CircuitState get circuitState {
    if (_lastRefreshFailureAt == null || _lastRefreshFailure == null) {
      return CircuitState.closed;
    }
    final timeSinceFailure = _clock().difference(_lastRefreshFailureAt!);
    if (timeSinceFailure < cooldownDuration) {
      return CircuitState.open;
    }
    return CircuitState.halfOpen;
  }

  /// Default circuit breaker decider policy: trip only on timeout, connection, or 500+ server errors.
  static bool _defaultTripCircuitBreakerDecider(Object error) {
    if (error is TimeoutException || error is RefreshTimeoutException)
      return true;
    if (error is DioException) {
      final type = error.type;
      if (type == DioExceptionType.connectionTimeout ||
          type == DioExceptionType.sendTimeout ||
          type == DioExceptionType.receiveTimeout ||
          type == DioExceptionType.connectionError) {
        return true;
      }
      final status = error.response?.statusCode;
      if (status != null && status >= 500) {
        return true;
      }
    }
    return false;
  }

  /// Blocks execution until the active token refresh process is complete.
  Future<void> checkForRefreshToken() async {
    if (_refreshFuture != null) {
      await _refreshFuture;
    }
  }

  /// Aborts any active token refresh HTTP requests.
  void cancelActiveRefresh() {
    _refreshCancelToken?.cancel(const RefreshCancelledException());
    _refreshCancelToken = null;
  }

  /// Safely executes observer notifications to safeguard pipeline transport errors.
  void _safeNotify(void Function() notification) {
    try {
      notification();
    } catch (_) {
      // Safely silent telemetry callbacks to avoid network execution disruption
    }
  }

  /// Evaluates the current state and triggers observer notifications on state transitions.
  void _evaluateCircuitStateChange() {
    final currentState = circuitState;
    if (_lastNotifiedCircuitState != currentState) {
      _lastNotifiedCircuitState = currentState;
      if (currentState == CircuitState.open) {
        metrics.incrementCircuitBreakerTrips();
      }
      _safeNotify(() => observer?.onCircuitStateChanged(currentState));
    }
  }

  /// Updates status and notifies all broadcast listeners.
  void _updateStatus(RefreshStatus newStatus) {
    if (_status != newStatus) {
      _status = newStatus;
      _statusController.add(newStatus);
    }
  }

  /// Closes internal stream controllers.
  void dispose() {
    _statusController.close();
  }

  /// Initiates or waits for token refresh in a concurrent-safe, locked way.
  Future<void> performTokenRefresh(
    Dio dio, [
    RefreshReason reason = RefreshReason.reactive,
  ]) async {
    // Evaluate if time elapsed transitions Circuit from Open to Half-Open
    _evaluateCircuitStateChange();

    final currentCircuitState = circuitState;

    // Fail-Fast Probing: In halfOpen state, only a single trial request is allowed.
    // This check MUST run before the _refreshFuture wait to prevent the thundering herd
    // from queuing behind the probe future and retrying simultaneously when it completes.
    if (currentCircuitState == CircuitState.halfOpen && _isProbing) {
      metrics.incrementThrottledRequests();
      final cooldownException = RefreshCooldownException(
        originalError: _lastRefreshFailure!,
        retryAfter: Duration.zero,
      );
      _safeNotify(() => observer?.onRefreshThrottled(cooldownException));
      throw cooldownException;
    }

    // Circuit Breaker: Throttles consecutive failed calls when the auth server is offline
    if (currentCircuitState == CircuitState.open) {
      metrics.incrementThrottledRequests();
      final timeSinceFailure = _clock().difference(_lastRefreshFailureAt!);
      final cooldownException = RefreshCooldownException(
        originalError: _lastRefreshFailure!,
        retryAfter: cooldownDuration - timeSinceFailure,
      );

      // Notify observer that request has been throttled (separating throttles from actual failures)
      _safeNotify(() => observer?.onRefreshThrottled(cooldownException));
      throw cooldownException;
    }

    if (_refreshFuture != null) {
      await _refreshFuture;
      return;
    }

    // Mark probe active if entering halfOpen state
    final isProbeRequest = currentCircuitState == CircuitState.halfOpen;
    if (isProbeRequest) {
      _isProbing = true;
    }

    final completer = Completer<void>();
    final future = completer.future;
    // Register a silent error handler wrapped in unawaited() to satisfy strict linter checks
    unawaited(future.catchError((err, stack) {}));
    _refreshFuture = future;
    _updateStatus(RefreshStatus.refreshing);

    // Track original refresh token to detect concurrent logout/invalidation during refresh
    final originalRefreshToken = tokenManager.refreshToken;

    // Create a new cancel token for this refresh process safely
    final refreshCancelToken = CancelToken();
    _refreshCancelToken = refreshCancelToken;

    // Notify observer that a fresh token refresh has officially initiated
    metrics.incrementRefreshAttempts();
    _safeNotify(() => observer?.onRefreshStarted(reason));

    try {
      // Build refresh client via cleanly separated dynamic cloning builder
      final refreshDio = _buildRefreshDio(dio);

      // Perform refresh utilizing the cancel token and configurable timeout duration
      final newStore = await onRefresh(
        refreshDio,
        tokenManager.tokenStore,
        refreshCancelToken,
      ).timeout(refreshTimeout);

      // Guard against concurrent session invalidation/logout during the active refresh request
      if (tokenManager.refreshToken != originalRefreshToken) {
        if (!completer.isCompleted) {
          completer.complete();
        }
        return;
      }

      // Secure storage/persistence wrapper raising TokenPersistenceException on hardware fail
      try {
        await tokenManager.setToken(newStore);
      } catch (persistError, persistSt) {
        final persistenceException = TokenPersistenceException(
          persistError,
          newStore,
        );
        // Safely notify that storage/keychain persistence failed
        _safeNotify(() => observer?.onPersistenceFailed(persistenceException));
        Error.throwWithStackTrace(persistenceException, persistSt);
      }

      // Reset circuit-breaker cached errors on a successful refresh
      _lastRefreshFailureAt = null;
      _lastRefreshFailure = null;
      _evaluateCircuitStateChange(); // transition back to closed!

      // Telemetry telemetry hook
      metrics.incrementSuccessfulRefreshes(_clock());
      _safeNotify(() => observer?.onRefreshSucceeded(newStore));

      if (!completer.isCompleted) {
        completer.complete();
      }
    } catch (e, st) {
      metrics.incrementFailedRefreshes(_clock());
      final dynamic mappedError = e is TimeoutException
          ? RefreshTimeoutException('Token refresh timed out', refreshTimeout)
          : e;

      // Trip circuit-breaker cooldown only for genuine network issues/timeouts/5xx status
      if (tripCircuitBreakerDecider(mappedError)) {
        _lastRefreshFailureAt = _clock();
        _lastRefreshFailure = mappedError;
        _evaluateCircuitStateChange(); // transition to open!
      }

      // Do NOT notify onRefreshFailed if it was a persistence exception since onPersistenceFailed was already fired
      if (mappedError is! TokenPersistenceException) {
        _safeNotify(() => observer?.onRefreshFailed(mappedError));
      }

      if (!completer.isCompleted) {
        completer.completeError(mappedError, st);
      }

      // Preserve native original stack trace cleanly
      Error.throwWithStackTrace(mappedError, st);
    } finally {
      // Reset probe flag unconditionally — only one probe runs at a time
      if (isProbeRequest) {
        _isProbing = false;
      }
      // Only clear if no new refresh cancel token has overtaken this one
      if (_refreshCancelToken == refreshCancelToken) {
        _refreshCancelToken = null;
      }
      // Only clear if no new refresh future has overtaken this one
      if (_refreshFuture == future) {
        _refreshFuture = null;
        _updateStatus(RefreshStatus.idle);
      }
    }
  }

  /// Clones the primary [Dio] client for executing isolated refresh calls.
  Dio _buildRefreshDio(Dio dio) {
    final refreshDio = Dio(
      BaseOptions(
        baseUrl: dio.options.baseUrl,
        connectTimeout: dio.options.connectTimeout,
        receiveTimeout: dio.options.receiveTimeout,
        sendTimeout: dio.options.sendTimeout,
        headers: {...dio.options.headers}..remove('Authorization'),
        extra: {
          ...dio.options.extra,
          DioRefreshKeys.skipRefresh: true,
          DioRefreshKeys.noRetry:
              true, // Instruct other retry systems to bypass the refresh endpoint
        },
        responseType: dio.options.responseType,
        contentType: dio.options.contentType,
        validateStatus: dio.options.validateStatus,
        receiveDataWhenStatusError: dio.options.receiveDataWhenStatusError,
        followRedirects: dio.options.followRedirects,
        maxRedirects: dio.options.maxRedirects,
        requestEncoder: dio.options.requestEncoder,
        responseDecoder: dio.options.responseDecoder,
        listFormat: dio.options.listFormat,
      ),
    );

    refreshDio.httpClientAdapter = dio.httpClientAdapter;
    refreshDio.transformer = dio.transformer;
    refreshDio.interceptors.addAll(
      dio.interceptors.where(
        (interceptor) => interceptor is! DioRefreshInterceptor,
      ),
    );

    return refreshDio;
  }
}
