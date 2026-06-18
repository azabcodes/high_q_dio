import 'dart:async';
import 'dart:io';

import 'package:dio/io.dart';
import 'package:dio_cache_interceptor/dio_cache_interceptor.dart';
import 'package:flutter/foundation.dart';

import '../high_q_dio_exports.dart';

class ApiClient extends BaseClient {
  final Dio client;
  final QueryClient queryClient;
  final DioRefreshInterceptor _refreshInterceptor;

  ApiClient({
    required this.client,
    required this._refreshInterceptor,
    required ICacheEngine cacheEngine,
    required IRequestDeduplicator deduplicator,
    required CancellationManager cancellationManager,
    FutureOr<String?> Function()? languageProvider,
    List<Interceptor>? additionalInterceptors,
  }) : queryClient = _createClient(
         client,
         cacheEngine,
         deduplicator,
         cancellationManager,
       ) {
    if (!kIsWeb) {
      _setupHttpClientAdapter();
    }
    _setupClientOptions();
    _setupInterceptors(
      languageProvider: languageProvider,
      additionalInterceptors: additionalInterceptors,
    );
  }

  /// Releases the [DioRefreshInterceptor] and its internal resources.
  /// Call this when the client is no longer needed (e.g. on logout or app teardown).
  void dispose() => _refreshInterceptor.dispose();

  static QueryClient _createClient(
    Dio client,
    ICacheEngine cacheEngine,
    IRequestDeduplicator deduplicator,
    CancellationManager cancellationManager,
  ) {
    final registry = QueryRegistry();
    final transport = DioTransport(client, cancellationManager);

    final queryEngine = QueryEngine(
      transport: transport,
      cacheEngine: cacheEngine,
      deduplicator: deduplicator,
      errorMapper: (e) => HandleApiError.handleDioError(e),
      registry: registry,
    );

    final mutationEngine = MutationEngine(
      transport: transport,
      cacheEngine: cacheEngine,
      errorMapper: (e) => HandleApiError.handleDioError(e),
    );

    return QueryClient(
      registry: registry,
      queryEngine: queryEngine,
      mutationEngine: mutationEngine,
      lifecycleAdapter: FlutterLifecycleAdapter(),
    );
  }

  void _setupHttpClientAdapter() {
    (client.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
      final HttpClient httpClient = HttpClient();
      if (!kReleaseMode) {
        httpClient.badCertificateCallback =
            (X509Certificate cert, String host, int port) => true;
      }
      return httpClient;
    };
  }

  void _setupClientOptions() {
    client.options
      ..receiveTimeout = const Duration(seconds: 25)
      ..connectTimeout = const Duration(seconds: 25)
      ..sendTimeout = const Duration(seconds: 25)
      ..responseType = ResponseType.json
      ..maxRedirects = 5
      ..followRedirects = true;
  }

  void _setupInterceptors({
    FutureOr<String?> Function()? languageProvider,
    List<Interceptor>? additionalInterceptors,
  }) {
    final cacheOptions = CacheOptions(
      store: MemCacheStore(),
      policy: CachePolicy.request,
      hitCacheOnNetworkFailure: true,
      maxStale: const Duration(days: 7),
      priority: CachePriority.normal,
      keyBuilder: CacheOptions.defaultCacheKeyBuilder,
      allowPostMethod: false,
    );

    client.interceptors.addAll([
      DioCacheInterceptor(options: cacheOptions),
      // HeaderInterceptor injects Accept + Accept-Language;
      // DioRefreshInterceptor merges the auth header on top and handles token refresh.
      HeaderInterceptor(languageProvider: languageProvider),
      _refreshInterceptor,
      ...?additionalInterceptors,
    ]);
  }

  @override
  void invalidateCache(String key) => queryClient.invalidateQueries([key]);

  @override
  void invalidateCacheByTag(String tag) => queryClient.invalidateQueries([tag]);

  @override
  void invalidateCacheByTags(List<String> tags) =>
      queryClient.invalidateQueries(tags);

  @override
  void clearCache() => queryClient.clearAll();

  @override
  FutureResult<T> request<T>({
    required String endPoint,
    required RequestMethod method,
    required Parser<T> parser,
    RequestConfig<T>? config,
  }) async {
    if (method == RequestMethod.get) {
      return queryClient.query<T>(
        endPoint: endPoint,
        parser: parser,
        config: config,
      );
    } else {
      return queryClient.mutate<T, dynamic, dynamic>(
        endPoint: endPoint,
        method: method,
        parser: parser,
        variables: config?.body,
        config: config,
      );
    }
  }

  @override
  Failure handleDioError({required DioException error}) {
    return HandleApiError.handleDioError(error);
  }

  // Convenience Wrappers
  @override
  FutureResult<T> get<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  }) => request<T>(
    endPoint: endPoint,
    method: RequestMethod.get,
    parser: parser,
    config: config,
  );

  @override
  FutureResult<T> post<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  }) {
    return request<T>(
      endPoint: endPoint,
      method: RequestMethod.post,
      parser: parser,
      config: config,
    );
  }

  @override
  FutureResult<T> put<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  }) {
    return request<T>(
      endPoint: endPoint,
      method: RequestMethod.put,
      parser: parser,
      config: config,
    );
  }

  @override
  FutureResult<T> delete<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  }) {
    return request<T>(
      endPoint: endPoint,
      method: RequestMethod.delete,
      parser: parser,
      config: config,
    );
  }

  @override
  FutureResult<T> patch<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  }) {
    return request<T>(
      endPoint: endPoint,
      method: RequestMethod.patch,
      parser: parser,
      config: config,
    );
  }

  @override
  Future<void> uploadLargeFile({
    required File file,
    required String createUploadSessionUrl,
    required String getUploadedChunksUrl,
    required String uploadChunkUrl,
    required String completeUploadUrl,
    int chunkSize = 1 * 1024 * 1024,
  }) async {
    final uploader = ResumeUploader(
      dio: client,
      baseUrl: client.options.baseUrl,
      createUploadSessionUrl: createUploadSessionUrl,
      getUploadedChunksUrl: getUploadedChunksUrl,
      uploadChunkUrl: uploadChunkUrl,
      completeUploadUrl: completeUploadUrl,
      chunkSize: chunkSize,
    );
    await uploader.uploadFile(file);
  }
}
