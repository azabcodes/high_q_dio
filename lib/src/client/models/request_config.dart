import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import 'query_models.dart';

enum RequestMethod {
  get,
  post,
  put,
  patch,
  delete,
  download,
  head,
  options,
}

enum CacheStrategy {
  networkOnly,
  cacheFirst,
  staleWhileRevalidate,
}

enum RequestPriority {
  low,
  normal,
  high,
}

typedef Parser<T> = FutureOr<T> Function(dynamic json);

class RequestConfig<T> {
  final Object? body;
  final Map<String, dynamic>? queryParameters;
  final Map<String, dynamic>? headers;
  final CancelToken? cancelToken;
  final ProgressCallback? onSendProgress;
  final ProgressCallback? onReceiveProgress;
  final String? savePath;
  final List<File>? files;
  final FormData? formData;
  final Options? options;
  final CacheStrategy cacheStrategy;
  final RequestPriority priority;
  final QueryKey? queryKey;

  // Advanced Features
  final List<String>? tags;
  final String? groupId;
  final bool deduplicate;
  final Duration? cacheDuration;
  final Duration? staleDuration;

  // Automated Cache Invalidation
  final List<String>? invalidateTagsOnSuccess;

  // Retry Policy
  final int retryCount;
  final Duration retryDelay;
  final bool Function(DioException)? retryCondition;

  // Lifecycle Hooks
  final void Function()? onStart;
  final void Function(T data)? onSuccess;
  final void Function(String message)? onFailure;

  const RequestConfig({
    this.body,
    this.queryParameters,
    this.headers,
    this.cancelToken,
    this.onSendProgress,
    this.onReceiveProgress,
    this.savePath,
    this.files,
    this.formData,
    this.options,
    this.cacheStrategy = CacheStrategy.networkOnly,
    this.priority = RequestPriority.normal,
    this.queryKey,
    this.tags,
    this.groupId,
    this.deduplicate = true,
    this.cacheDuration,
    this.staleDuration,
    this.invalidateTagsOnSuccess,
    this.retryCount = 0,
    this.retryDelay = const Duration(seconds: 2),
    this.retryCondition,
    this.onStart,
    this.onSuccess,
    this.onFailure,
  });

  RequestConfig<T> copyWith({
    Object? body,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
    String? savePath,
    List<File>? files,
    FormData? formData,
    Options? options,
    CacheStrategy? cacheStrategy,
    RequestPriority? priority,
    QueryKey? queryKey,
    List<String>? tags,
    String? groupId,
    bool? deduplicate,
    Duration? cacheDuration,
    Duration? staleDuration,
    List<String>? invalidateTagsOnSuccess,
    int? retryCount,
    Duration? retryDelay,
    bool Function(DioException)? retryCondition,
    void Function()? onStart,
    void Function(T data)? onSuccess,
    void Function(String message)? onFailure,
  }) {
    return RequestConfig<T>(
      body: body ?? this.body,
      queryParameters: queryParameters ?? this.queryParameters,
      headers: headers ?? this.headers,
      cancelToken: cancelToken ?? this.cancelToken,
      onSendProgress: onSendProgress ?? this.onSendProgress,
      onReceiveProgress: onReceiveProgress ?? this.onReceiveProgress,
      savePath: savePath ?? this.savePath,
      files: files ?? this.files,
      formData: formData ?? this.formData,
      options: options ?? this.options,
      cacheStrategy: cacheStrategy ?? this.cacheStrategy,
      priority: priority ?? this.priority,
      queryKey: queryKey ?? this.queryKey,
      tags: tags ?? this.tags,
      groupId: groupId ?? this.groupId,
      deduplicate: deduplicate ?? this.deduplicate,
      cacheDuration: cacheDuration ?? this.cacheDuration,
      staleDuration: staleDuration ?? this.staleDuration,
      invalidateTagsOnSuccess: invalidateTagsOnSuccess ?? this.invalidateTagsOnSuccess,
      retryCount: retryCount ?? this.retryCount,
      retryDelay: retryDelay ?? this.retryDelay,
      retryCondition: retryCondition ?? this.retryCondition,
      onStart: onStart ?? this.onStart,
      onSuccess: onSuccess ?? this.onSuccess,
      onFailure: onFailure ?? this.onFailure,
    );
  }
}
