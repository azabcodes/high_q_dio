import 'dart:async';

import '../../high_q_dio_exports.dart';

typedef OnRefreshCallback =
    Future<TokenStore> Function(
      Dio dio,
      TokenStore tokenStore,
      CancelToken cancelToken,
    );

typedef ShouldRefreshCallback = bool Function(Response<dynamic>?);

/// Classification of how the interceptor should handle a failed request or error.
enum RetryDisposition {
  /// Refresh tokens and retry the request.
  refreshAndRetry,

  /// Retry the request without refreshing tokens (e.g. transient 503 error).
  retryOnly,

  /// Fail immediately — do not retry or refresh.
  fail,

  /// Session is expired beyond recovery — clear credentials and fail.
  logout,

  /// Throttle — circuit breaker or rate limit applies.
  throttle,
}

/// Classifier mapping request responses/errors to specific retry dispositions.
typedef RetryClassifier =
    RetryDisposition Function(Response<dynamic>? response, DioException? error);

typedef TokenHeaderCallback = Map<String, String> Function(TokenStore);

/// Strategy interface for providing authentication headers.
abstract class AuthHeaderProvider {
  Map<String, String> getHeaders(TokenStore tokenStore);
}

/// A default header provider that wraps a [TokenHeaderCallback] callback.
class DefaultAuthHeaderProvider implements AuthHeaderProvider {
  final TokenHeaderCallback callback;

  const DefaultAuthHeaderProvider(this.callback);

  @override
  Map<String, String> getHeaders(TokenStore tokenStore) => callback(tokenStore);
}

/// Standard out-of-the-box Bearer authentication header provider strategy.
class BearerAuthHeaderProvider implements AuthHeaderProvider {
  final String headerName;
  const BearerAuthHeaderProvider({this.headerName = 'Authorization'});

  @override
  Map<String, String> getHeaders(TokenStore tokenStore) {
    final token = tokenStore.accessToken;
    if (token == null || token.trim().isEmpty) return {};
    return {headerName: 'Bearer $token'};
  }
}

typedef TokenPersistenceCallback = Future<void> Function(TokenStore);

typedef SessionExpiredDecider = bool Function(DioException error);

typedef RequestDataFactory = FutureOr<dynamic> Function();

typedef ShouldRetryRequest = bool Function(RequestOptions request);

typedef ShouldRefreshAheadCallback =
    FutureOr<bool> Function(TokenStore tokenStore);

typedef TripCircuitBreakerDecider = bool Function(Object error);

/// The state of the circuit breaker protection.
enum CircuitState {
  /// Normal request flow execution.
  closed,

  /// Active cooldown protects auth server; calls throttle immediately.
  open,

  /// Cooldown window passed; exactly one request is allowed to check server health.
  halfOpen,
}

/// The underlying cause for initiating a token refresh operation.
enum RefreshReason {
  /// Initiated proactively before request execution (e.g. JWT is near expiration).
  proactive,

  /// Initiated reactively after receiving an auth failure (e.g. 401 Unauthorized).
  reactive,

  /// Initiated manually by external business logic.
  manual,
}

/// The state of the active token refresh coordinator.
enum RefreshStatus {
  /// The coordinator is idle; no token refresh is currently running.
  idle,

  /// The coordinator is actively refreshing credentials.
  refreshing,
}

/// Telemetry observer to monitor interceptor lifecycle events and retry streams.
abstract class DioRefreshObserver {
  const DioRefreshObserver();

  /// Fired when an active token refresh operation is started.
  void onRefreshStarted(RefreshReason reason) {}

  /// Fired when a token refresh operation succeeds.
  void onRefreshSucceeded(TokenStore newTokens) {}

  /// Fired when a token refresh operation fails due to network/server transport issues.
  void onRefreshFailed(Object error) {}

  /// Fired when secure storage keychain persistence fails.
  void onPersistenceFailed(TokenPersistenceException exception) {}

  /// Fired when a token refresh request is explicitly throttled by the circuit breaker cooldown.
  void onRefreshThrottled(RefreshCooldownException exception) {}

  /// Fired right before a request retry is scheduled.
  void onRetry(RequestOptions request, int retryCount) {}

  /// Fired when the circuit breaker shifts states.
  void onCircuitStateChanged(CircuitState state) {}
}

/// Centralized configuration keys utilized in Dio request options extra dictionary.
class DioRefreshKeys {
  static const String skipRefresh = 'skipRefresh';
  static const String noRetry = 'noRetry';
  static const String retryCount = 'retryCount';
  static const String fromRetry = 'fromRetry';
  static const String recreateData = 'recreateData';
  static const String disableAuth = 'disableAuth';
}

/// Abstraction over system clock for testable time control.
typedef Clock = DateTime Function();

/// Default production clock.
DateTime defaultClock() => DateTime.now();

/// A thread-safe, lightweight telemetry metrics tracker storing token refresh activity and counts.
class RefreshMetrics {
  int _totalRefreshAttempts = 0;
  int _successfulRefreshes = 0;
  int _failedRefreshes = 0;
  int _throttledRequests = 0;
  int _totalRetries = 0;
  int _circuitBreakerTrips = 0;
  DateTime? _lastSuccessfulRefresh;
  DateTime? _lastFailedRefresh;

  RefreshMetrics();

  int get totalRefreshAttempts => _totalRefreshAttempts;
  int get successfulRefreshes => _successfulRefreshes;
  int get failedRefreshes => _failedRefreshes;
  int get throttledRequests => _throttledRequests;
  int get totalRetries => _totalRetries;
  int get circuitBreakerTrips => _circuitBreakerTrips;
  DateTime? get lastSuccessfulRefresh => _lastSuccessfulRefresh;
  DateTime? get lastFailedRefresh => _lastFailedRefresh;

  void incrementRefreshAttempts() => _totalRefreshAttempts++;
  void incrementSuccessfulRefreshes(DateTime time) {
    _successfulRefreshes++;
    _lastSuccessfulRefresh = time;
  }

  void incrementFailedRefreshes(DateTime time) {
    _failedRefreshes++;
    _lastFailedRefresh = time;
  }

  void incrementThrottledRequests() => _throttledRequests++;
  void incrementRetries() => _totalRetries++;
  void incrementCircuitBreakerTrips() => _circuitBreakerTrips++;

  Map<String, dynamic> toJson() => {
    'totalRefreshAttempts': _totalRefreshAttempts,
    'successfulRefreshes': _successfulRefreshes,
    'failedRefreshes': _failedRefreshes,
    'throttledRequests': _throttledRequests,
    'totalRetries': _totalRetries,
    'circuitBreakerTrips': _circuitBreakerTrips,
    'lastSuccessfulRefresh': _lastSuccessfulRefresh?.toIso8601String(),
    'lastFailedRefresh': _lastFailedRefresh?.toIso8601String(),
  };

  void reset() {
    _totalRefreshAttempts = 0;
    _successfulRefreshes = 0;
    _failedRefreshes = 0;
    _throttledRequests = 0;
    _totalRetries = 0;
    _circuitBreakerTrips = 0;
    _lastSuccessfulRefresh = null;
    _lastFailedRefresh = null;
  }

  @override
  String toString() => 'RefreshMetrics(${toJson()})';
}

/// Dynamic key generator function mapping a RequestOptions to a unique string signature for request deduplication.
typedef RequestDeduplicationKey = String Function(RequestOptions options);

/// Default request deduplication key generator.
String defaultDeduplicationKey(RequestOptions options) =>
    '${options.method.toUpperCase()}:${options.uri.toString()}';
