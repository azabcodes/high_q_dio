import 'dart:io';

import '../high_q_dio_exports.dart';

abstract class BaseClient {
  Failure handleDioError({required DioException error});

  Future<void> uploadLargeFile({
    required File file,
    required String createUploadSessionUrl,
    required String getUploadedChunksUrl,
    required String uploadChunkUrl,
    required String completeUploadUrl,
    int chunkSize = 1 * 1024 * 1024,
  });

  FutureResult<T> request<T>({
    required String endPoint,
    required RequestMethod method,
    required Parser<T> parser,
    RequestConfig<T>? config,
  });

  FutureResult<T> get<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  });

  FutureResult<T> post<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  });

  FutureResult<T> put<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  });

  FutureResult<T> delete<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  });

  FutureResult<T> patch<T>({
    required String endPoint,
    required Parser<T> parser,
    RequestConfig<T>? config,
  });

  void invalidateCache(String key);
  void invalidateCacheByTag(String tag);
  void invalidateCacheByTags(List<String> tags);
  void clearCache();
}
