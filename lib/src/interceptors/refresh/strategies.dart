import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'types.dart';

/// Packed context details evaluated during request retry decisions.
class RetryContext {
  final RequestOptions request;
  final DioException error;
  final int retryCount;

  const RetryContext({
    required this.request,
    required this.error,
    required this.retryCount,
  });
}

/// Interface for designing customizable request retry schemes.
abstract class RetryStrategy {
  const RetryStrategy();

  /// Decides if the failed request options should trigger a retry attempt.
  bool shouldRetry(RetryContext context);

  /// Calculates the backoff delay before executing the next retry request.
  Duration getRetryDelay(RetryContext context);
}

/// Standard, backwards-compatible, constant-delay retry strategy.
class DefaultRetryStrategy extends RetryStrategy {
  final int maxRetries;
  final ShouldRetryRequest shouldRetryRequest;
  final Duration backoffDuration;

  const DefaultRetryStrategy({
    this.maxRetries = 1,
    required this.shouldRetryRequest,
    this.backoffDuration = Duration.zero,
  });

  @override
  bool shouldRetry(RetryContext context) {
    return context.retryCount < maxRetries && shouldRetryRequest(context.request);
  }

  @override
  Duration getRetryDelay(RetryContext context) => backoffDuration;
}

/// Robust exponential backoff retry strategy with configurable multipliers and randomized jitter.
class ExponentialBackoffRetryStrategy extends RetryStrategy {
  static final _random = math.Random();

  final int maxRetries;
  final ShouldRetryRequest shouldRetryRequest;
  final Duration baseDelay;
  final Duration maxDelay;
  final double multiplier;
  final bool useJitter;

  const ExponentialBackoffRetryStrategy({
    this.maxRetries = 3,
    required this.shouldRetryRequest,
    this.baseDelay = const Duration(milliseconds: 500),
    this.maxDelay = const Duration(seconds: 10),
    this.multiplier = 2.0,
    this.useJitter = true,
  });

  @override
  bool shouldRetry(RetryContext context) {
    return context.retryCount < maxRetries && shouldRetryRequest(context.request);
  }

  @override
  Duration getRetryDelay(RetryContext context) {
    final retryCount = context.retryCount;
    if (retryCount == 0) return Duration.zero;

    // exponential backoff: baseDelay * multiplier^(retryCount - 1)
    double tempDelay = (baseDelay.inMilliseconds * math.pow(multiplier, retryCount - 1)).toDouble();

    // Clamp to maxDelay (with isFinite guard for degenerate exponent overflow)
    if (!tempDelay.isFinite || tempDelay > maxDelay.inMilliseconds) {
      tempDelay = maxDelay.inMilliseconds.toDouble();
    }

    if (useJitter) {
      // Add random jitter between 0.5 and 1.5 of the calculated delay
      final jitterMultiplier = 0.5 + _random.nextDouble();
      tempDelay = tempDelay * jitterMultiplier;
    }

    return Duration(milliseconds: tempDelay.round());
  }
}

/// Contract for orchestrating the execution of retried HTTP requests.
abstract class RetryExecutor {
  const RetryExecutor();

  /// Executes the retried HTTP request using the active client and options.
  Future<Response<dynamic>> executeRetry(Dio dio, RequestOptions options);
}

/// Standard implementation of the [RetryExecutor] delegating to Dio's native fetch.
class DefaultRetryExecutor extends RetryExecutor {
  const DefaultRetryExecutor();

  @override
  Future<Response<dynamic>> executeRetry(Dio dio, RequestOptions options) {
    return dio.fetch(options);
  }
}
