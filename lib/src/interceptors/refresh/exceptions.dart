import '../../high_q_dio_exports.dart';

/// Exception thrown when a token refresh request is explicitly cancelled due to logouts or session changes.
class RefreshCancelledException implements Exception {
  final String message;
  const RefreshCancelledException([
    this.message = 'Refresh cancelled due to logout/invalidation',
  ]);

  @override
  String toString() => 'RefreshCancelledException: $message';
}

/// Domain-specific exception thrown when a token refresh request exceeds its allocated timeout duration.
class RefreshTimeoutException implements Exception {
  final String message;
  final Duration timeout;
  const RefreshTimeoutException(this.message, this.timeout);

  @override
  String toString() =>
      'RefreshTimeoutException: $message (Timeout: ${timeout.inSeconds}s)';
}

/// Resiliency exception thrown when the circuit breaker cooldown throttles a refresh attempt.
class RefreshCooldownException implements Exception {
  final Object originalError;
  final Duration retryAfter;

  const RefreshCooldownException({
    required this.originalError,
    required this.retryAfter,
  });

  @override
  String toString() =>
      'RefreshCooldownException: Throttled by circuit breaker. Retry after ${retryAfter.inMilliseconds}ms. Original error: $originalError';
}

/// Exception thrown when storing/persisting tokens securely fails.
class TokenPersistenceException implements Exception {
  final Object originalError;
  final TokenStore tokenStore;

  const TokenPersistenceException(this.originalError, this.tokenStore);

  @override
  String toString() =>
      'TokenPersistenceException: Failed to persist tokens securely. Original error: $originalError';
}
