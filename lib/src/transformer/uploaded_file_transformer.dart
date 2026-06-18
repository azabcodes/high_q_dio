import 'dart:io';
import 'package:dio/dio.dart';

class UploadedFileTransformer extends BackgroundTransformer {
  @override
  Future<String> transformRequest(RequestOptions options) async {
    if (options.data is List<File>) {
      final List<File> files = options.data as List<File>;
      final formData = FormData();

      for (int i = 0; i < files.length; i++) {
        final file = files[i];
        formData.files.add(
          MapEntry(
            'attachments[]',
            await MultipartFile.fromFile(
              file.path,
              filename: file.path.split('/').last,
            ),
          ),
        );
      }

      options.data = formData;
    } else if (options.data is File) {
      final File file = options.data as File;
      final formData = FormData();

      formData.files.add(
        MapEntry(
          'photo',
          await MultipartFile.fromFile(
            file.path,
            filename: file.path.split('/').last,
          ),
        ),
      );

      options.data = formData;
    } else if (options.data is Map<String, dynamic>) {
      final Map<String, dynamic> map = options.data as Map<String, dynamic>;
      bool hasFile = false;
      for (final value in map.values) {
        if (value is File ||
            value is List<File> ||
            (value is Iterable && value.any((e) => e is File))) {
          hasFile = true;
          break;
        }
      }

      if (hasFile) {
        final formDataMap = <String, dynamic>{};
        for (final entry in map.entries) {
          final key = entry.key;
          final value = entry.value;
          if (value is File) {
            formDataMap[key] = await MultipartFile.fromFile(
              value.path,
              filename: value.path.split('/').last,
            );
          } else if (value is List<File>) {
            final multipartFiles = <MultipartFile>[];
            for (final file in value) {
              multipartFiles.add(
                await MultipartFile.fromFile(
                  file.path,
                  filename: file.path.split('/').last,
                ),
              );
            }
            formDataMap['$key[]'] = multipartFiles;
          } else if (value is Iterable && value.any((e) => e is File)) {
            final multipartFiles = <MultipartFile>[];
            for (final item in value) {
              if (item is File) {
                multipartFiles.add(
                  await MultipartFile.fromFile(
                    item.path,
                    filename: item.path.split('/').last,
                  ),
                );
              }
            }
            formDataMap['$key[]'] = multipartFiles;
          } else {
            formDataMap[key] = value;
          }
        }
        options.data = FormData.fromMap(formDataMap);
      }
    }

    return super.transformRequest(options);
  }
}
