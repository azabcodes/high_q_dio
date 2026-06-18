import 'dart:async';

import 'package:dio/dio.dart';

class DefaultRetryEvaluator {
  DefaultRetryEvaluator(
    this._retryableStatuses, {
    Set<int>? excludedStatuses,
  }) : _excludedStatuses = excludedStatuses ?? _defaultExcludedStatuses;

  final Set<int> _retryableStatuses;

  /// Status codes that should never be retried by RetryInterceptor.
  /// Defaults to auth statuses (401, 403) which are DioRefreshInterceptor's responsibility.
  final Set<int> _excludedStatuses;

  static const Set<int> _defaultExcludedStatuses = {401, 403};

  int currentAttempt = 0;

  /// Returns true only if the response hasn't been cancelled
  ///   or got a bad status code.
  FutureOr<bool> evaluate(DioException error, int attempt) {
    bool shouldRetry;
    if (error.type == DioExceptionType.badResponse) {
      final statusCode = error.response?.statusCode;
      if (statusCode != null) {
        // Never retry auth failures — they belong to DioRefreshInterceptor
        if (_excludedStatuses.contains(statusCode)) {
          shouldRetry = false;
        } else {
          shouldRetry = isRetryable(statusCode);
        }
      } else {
        shouldRetry = true;
      }
    } else {
      shouldRetry = error.type != DioExceptionType.cancel && error.error is! FormatException;
    }
    currentAttempt = attempt;
    return shouldRetry;
  }

  bool isRetryable(int statusCode) => _retryableStatuses.contains(statusCode);
}
