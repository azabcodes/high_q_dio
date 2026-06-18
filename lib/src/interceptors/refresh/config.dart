import '../../high_q_dio_exports.dart';

/// Package-level configuration options container for the Dio Refresh Interceptor.
class DioRefreshConfig {
  final TokenManager tokenManager;
  final OnRefreshCallback onRefresh;
  final ShouldRefreshCallback? shouldRefresh;
  final AuthHeaderProvider authHeaderProvider;
  final RetryClassifier? retryClassifier;
  final SessionExpiredDecider? sessionExpiredDecider;
  final ShouldRetryRequest? shouldRetryRequest;
  final ShouldRefreshAheadCallback? shouldRefreshAhead;
  final Duration refreshTimeout;
  final int maxRetries;

  /// Lightweight circuit breaker window duration. Defaults to 5 seconds.
  final Duration cooldownDuration;

  /// Decides if a token refresh error should trip the circuit breaker.
  final TripCircuitBreakerDecider? tripCircuitBreakerDecider;

  /// Custom request retry strategy.
  final RetryStrategy? retryStrategy;

  /// Custom request retry executor.
  final RetryExecutor? retryExecutor;

  /// Optional telemetry observer instance.
  final DioRefreshObserver? observer;

  /// Abstraction over system clock for testable time control.
  final Clock clock;

  /// Optional deduplication key generator for concurrent request suppression.
  final RequestDeduplicationKey? requestDeduplicationKey;

  const DioRefreshConfig({
    required this.tokenManager,
    required this.onRefresh,
    this.shouldRefresh,
    required this.authHeaderProvider,
    this.retryClassifier,
    this.sessionExpiredDecider,
    this.shouldRetryRequest,
    this.shouldRefreshAhead,
    this.refreshTimeout = const Duration(seconds: 20),
    this.maxRetries = 1,
    this.cooldownDuration = const Duration(seconds: 5),
    this.tripCircuitBreakerDecider,
    this.retryStrategy,
    this.retryExecutor,
    this.observer,
    this.clock = defaultClock,
    this.requestDeduplicationKey,
  }) : assert(maxRetries >= 0, 'maxRetries must be greater than or equal to 0'),
       assert(
         shouldRefresh != null || retryClassifier != null,
         'Either shouldRefresh or retryClassifier must be provided',
       );

  DioRefreshConfig copyWith({
    TokenManager? tokenManager,
    OnRefreshCallback? onRefresh,
    ShouldRefreshCallback? shouldRefresh,
    AuthHeaderProvider? authHeaderProvider,
    RetryClassifier? retryClassifier,
    SessionExpiredDecider? sessionExpiredDecider,
    ShouldRetryRequest? shouldRetryRequest,
    ShouldRefreshAheadCallback? shouldRefreshAhead,
    Duration? refreshTimeout,
    int? maxRetries,
    Duration? cooldownDuration,
    TripCircuitBreakerDecider? tripCircuitBreakerDecider,
    RetryStrategy? retryStrategy,
    RetryExecutor? retryExecutor,
    DioRefreshObserver? observer,
    Clock? clock,
    RequestDeduplicationKey? requestDeduplicationKey,
  }) {
    return DioRefreshConfig(
      tokenManager: tokenManager ?? this.tokenManager,
      onRefresh: onRefresh ?? this.onRefresh,
      shouldRefresh: shouldRefresh ?? this.shouldRefresh,
      authHeaderProvider: authHeaderProvider ?? this.authHeaderProvider,
      retryClassifier: retryClassifier ?? this.retryClassifier,
      sessionExpiredDecider:
          sessionExpiredDecider ?? this.sessionExpiredDecider,
      shouldRetryRequest: shouldRetryRequest ?? this.shouldRetryRequest,
      shouldRefreshAhead: shouldRefreshAhead ?? this.shouldRefreshAhead,
      refreshTimeout: refreshTimeout ?? this.refreshTimeout,
      maxRetries: maxRetries ?? this.maxRetries,
      cooldownDuration: cooldownDuration ?? this.cooldownDuration,
      tripCircuitBreakerDecider:
          tripCircuitBreakerDecider ?? this.tripCircuitBreakerDecider,
      retryStrategy: retryStrategy ?? this.retryStrategy,
      retryExecutor: retryExecutor ?? this.retryExecutor,
      observer: observer ?? this.observer,
      clock: clock ?? this.clock,
      requestDeduplicationKey:
          requestDeduplicationKey ?? this.requestDeduplicationKey,
    );
  }
}
