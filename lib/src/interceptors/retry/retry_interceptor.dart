import 'dart:async';

import 'package:dio/dio.dart';

import '../../high_q_dio_exports.dart';

class RetryInterceptor extends Interceptor {
  final Dio dio;
  final void Function(String message)? logPrint;
  final int retries;
  final bool ignoreRetryEvaluatorExceptions;
  final List<Duration> retryDelays;
  final RetryEvaluator _retryEvaluator;
  final Set<int> retryableExtraStatuses;
  static final FutureOr<bool> Function(DioException error, int attempt)
  defaultRetryEvaluator = DefaultRetryEvaluator(
    StatusCode.defaultRetryableStatuses,
  ).evaluate;

  RetryInterceptor({
    required this.dio,
    this.logPrint,
    required this.retries,
    required this.retryDelays,
    RetryEvaluator? retryEvaluator,
    this.ignoreRetryEvaluatorExceptions = false,
    this.retryableExtraStatuses = const {},
  }) : _retryEvaluator =
           retryEvaluator ??
           DefaultRetryEvaluator({
             ...StatusCode.defaultRetryableStatuses,
             ...retryableExtraStatuses,
           }).evaluate {
    if (retryEvaluator != null && retryableExtraStatuses.isNotEmpty) {
      throw ArgumentError(
        '[retryableExtraStatuses] works only if [retryEvaluator] is null.'
            ' Set either [retryableExtraStatuses] or [retryEvaluator].'
            ' Not both.',
        'retryableExtraStatuses',
      );
    }
    if (retries < 0) {
      throw ArgumentError('[retries] cannot be less than 0', 'retries');
    }
  }

  Future<bool> _shouldRetry(DioException error, int attempt) async {
    try {
      return await _retryEvaluator(error, attempt);
    } catch (e) {
      logPrint?.call('There was an exception in _retryEvaluator: $e');
      if (!ignoreRetryEvaluatorExceptions) {
        rethrow;
      }
    }
    return true;
  }

  @override
  Future<dynamic> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    // Skip retry if explicitly disabled, if flagged as noRetry by DioRefreshInterceptor
    // (e.g. refresh endpoint clones), or if this is already a retried refresh request.
    if (err.requestOptions.disableRetry ||
        err.requestOptions.noRetry ||
        err.requestOptions.fromRetry) {
      return super.onError(err, handler);
    }
    bool isRequestCancelled() =>
        err.requestOptions.cancelToken?.isCancelled ?? false;

    final attempt = err.requestOptions._attempt + 1;
    final shouldRetry = attempt <= retries && await _shouldRetry(err, attempt);
    if (!shouldRetry) {
      return super.onError(err, handler);
    }

    err.requestOptions._attempt = attempt;
    final delay = _getDelay(attempt);
    logPrint?.call(
      '[Request Retry Info]\n'
      '----------------------------------------\n'
      'Request URL   : ${err.requestOptions.path}\n'
      'Attempt       : $attempt/$retries\n'
      'Delay         : ${delay.inMilliseconds} ms\n'
      'Error Type    : ${err.type}\n'
      'Error Message : ${err.error ?? err}\n'
      '----------------------------------------\n'
      'Retrying...\n',
    );

    var requestOptions = err.requestOptions;
    if (requestOptions.data is FormData) {
      requestOptions = _recreateOptions(err.requestOptions);
    }

    if (delay != Duration.zero) {
      await Future<void>.delayed(delay);
    }
    if (isRequestCancelled()) {
      logPrint?.call('Request was cancelled. Cancel retrying.');
      return super.onError(err, handler);
    }

    try {
      await dio
          .fetch<void>(requestOptions)
          .then((value) => handler.resolve(value));
    } on DioException catch (e) {
      super.onError(e, handler);
    }
  }

  Duration _getDelay(int attempt) {
    if (retryDelays.isEmpty) return Duration.zero;
    return attempt - 1 < retryDelays.length
        ? retryDelays[attempt - 1]
        : retryDelays.last;
  }

  RequestOptions _recreateOptions(RequestOptions options) {
    if (options.data is! FormData) {
      throw ArgumentError(
        'requestOptions.data is not FormData',
        'requestOptions',
      );
    }
    final formData = options.data as FormData;
    final newFormData = formData.clone();
    return options.copyWith(data: newFormData);
  }
}

const _kDisableRetryKey = 'ro_disable_retry';

extension RequestOptionsX on RequestOptions {
  static const _kAttemptKey = 'ro_attempt';

  int get attempt => _attempt;

  bool get disableRetry => (extra[_kDisableRetryKey] as bool?) ?? false;

  set disableRetry(bool value) => extra[_kDisableRetryKey] = value;

  int get _attempt => (extra[_kAttemptKey] as int?) ?? 0;

  set _attempt(int value) => extra[_kAttemptKey] = value;
}

extension OptionsX on Options {
  bool get disableRetry => (extra?[_kDisableRetryKey] as bool?) ?? false;

  set disableRetry(bool value) {
    extra = Map.of(extra ??= <String, dynamic>{});
    extra![_kDisableRetryKey] = value;
  }
}

typedef RetryEvaluator =
    FutureOr<bool> Function(DioException error, int attempt);
