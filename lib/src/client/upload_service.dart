import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../high_q_dio_exports.dart';

class ResumeUploader {
  final Dio dio;
  final String baseUrl;
  final String createUploadSessionUrl;
  final String getUploadedChunksUrl;
  final String uploadChunkUrl;
  final String completeUploadUrl;
  final int chunkSize;

  ResumeUploader({
    required this.dio,
    required this.baseUrl,
    required this.uploadChunkUrl,
    required this.completeUploadUrl,
    required this.createUploadSessionUrl,
    required this.getUploadedChunksUrl,
    this.chunkSize = 1 * 1024 * 1024, // 1 MB
  });

  /// Main method to handle the whole flow
  Future<void> uploadFile(File file) async {
    final fileName = p.basename(file.path);
    final fileSize = await file.length();
    final totalChunks = (fileSize / chunkSize).ceil();

    // 1) Create session
    final sessionId = await createUploadSession(fileName, fileSize);

    // 2) Check uploaded chunks
    final uploadedChunks = await getUploadedChunks(sessionId);

    // 3) Upload missing chunks
    for (var i = 0; i < totalChunks; i++) {
      if (!uploadedChunks.contains(i)) {
        await uploadChunk(
          sessionId: sessionId,
          file: file,
          chunkIndex: i,
          fileName: fileName,
          totalChunks: totalChunks,
        );
      } else {
        if (kDebugMode) {
          print('[Uploader] Skipping chunk $i (already uploaded)');
        }
      }
    }

    // 4) Complete upload
    await completeUpload(sessionId, fileName, totalChunks);
    if (kDebugMode) {
      print('[Uploader] Upload complete!');
    }
  }

  /// Create or reuse an upload session
  Future<String> createUploadSession(String fileName, int fileSize) async {
    final totalChunks = (fileSize / chunkSize).ceil();
    if (kDebugMode) {
      print(
        '[Uploader] createUploadSession(): Preparing request...\n'
        '[Uploader] URL: $createUploadSessionUrl\n'
        '[Uploader] fileName: $fileName\n'
        '[Uploader] fileSize: $fileSize bytes'
      );
    }

    try {
      final response = await dio.post(
        createUploadSessionUrl,
        data: {
          'fileName': fileName,
          'fileSize': fileSize,
          'totalChunks': totalChunks,
        },
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      if (kDebugMode) {
        print(
          '[Uploader] Response status: ${response.statusCode}\n'
          '[Uploader] Response data: ${response.data}'
        );
      }

      if (response.statusCode == 200) {
        final data = response.data is String
            ? jsonDecode(response.data)
            : response.data;

        if (data['status'] == 'ok' && data['sessionId'] != null) {
          if (kDebugMode) {
            print("[Uploader] Session created successfully. ID: ${data['sessionId']}");
          }
          return data['sessionId'];
        } else {
          throw Exception(
            'Server returned error: ${data['message'] ?? 'Unknown error'}',
          );
        }
      } else {
        throw Exception('HTTP error: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (kDebugMode) {
        print(
          '[Uploader] Dio error type: ${e.type}\n'
          '[Uploader] Dio error message: ${e.message}'
        );
      }
      if (e.response != null) {
        if (kDebugMode) {
          print(
            '[Uploader] Dio error response code: ${e.response?.statusCode}\n'
            '[Uploader] Dio error response data: ${e.response?.data}'
          );
        }
      }
      rethrow;
    } catch (e, stack) {
      if (kDebugMode) {
        print('[Uploader] Unexpected error: $e\n$stack');
      }
      rethrow;
    }
  }

  /// Get already uploaded chunk indices
  Future<List<int>> getUploadedChunks(String sessionId) async {
    if (kDebugMode) {
      print('[Uploader] getUploadedChunks(): Checking...');
    }

    final response = await dio.get(
      getUploadedChunksUrl,
      queryParameters: {'sessionId': sessionId},
    );
    if (kDebugMode) {
      print('[Uploader]   Response: ${response.data}');
    }

    if (response.statusCode == 200) {
      return List<int>.from(response.data['uploadedChunks'] ?? []);
    }
    throw Exception('Failed to fetch uploaded chunks');
  }

  /// Upload one chunk
  Future<void> uploadChunk({
    required String sessionId,
    required File file,
    required int chunkIndex,
    required String fileName,
    required int totalChunks,
  }) async {
    final raf = file.openSync(mode: FileMode.read);
    raf.setPositionSync(chunkIndex * chunkSize);
    final bytes = raf.readSync(chunkSize);
    raf.closeSync();
    if (kDebugMode) {
      print('[Uploader] uploadChunk($chunkIndex) size: ${bytes.length} bytes');
    }

    final formData = FormData.fromMap({
      'sessionId': sessionId,
      'chunkIndex': chunkIndex,
      'fileName': fileName,
      'totalChunks': totalChunks,
      'chunk': MultipartFile.fromBytes(bytes, filename: 'chunk_$chunkIndex'),
    });

    final response = await dio.post(uploadChunkUrl, data: formData);
    if (kDebugMode) {
      print('[Uploader]   Response: ${response.data}');
    }

    if (response.statusCode != 200 || response.data['status'] != 'ok') {
      throw Exception('Chunk $chunkIndex failed to upload');
    }
  }

  /// Complete the upload
  Future<void> completeUpload(
    String sessionId,
    String fileName,
    int totalChunks,
  ) async {
    if (kDebugMode) {
      print('[Uploader] completeUpload(): Finalizing...');
    }

    final response = await dio.post(
      completeUploadUrl,
      data: FormData.fromMap({
        'sessionId': sessionId,
        'fileName': fileName,
        'totalChunks': totalChunks,
      }),
    );
    if (kDebugMode) {
      print('[Uploader]   Response: ${response.data}');
    }

    if (response.statusCode != 200 || response.data['status'] != 'ok') {
      throw Exception('Failed to complete upload');
    }
  }
}
