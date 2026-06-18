import 'package:flutter/foundation.dart';
import '../high_q_dio_exports.dart';

class HandleApiError {
  static Failure handleDioError(DioException error) {
    if (kDebugMode) {
      print(
        '\n[HandleApiError]'
        '\nError Type ==> ${error.type}'
        '\nPath       ==> ${error.requestOptions.path}'
        '\nData       ==> ${error.requestOptions.data}'
        '\nResponse   ==> ${error.response?.data}',
      );
    }

    final message = extractMessage(error.response?.data);

    return ServerFailure(message: message);
  }

  /// Extracts the most relevant error message from the response data
  static String extractMessage(dynamic errorData) {
    if (errorData == null) return 'An unexpected error occurred';

    if (errorData is Map<String, dynamic>) {
      if (errorData.containsKey('errors')) {
        final errors = errorData['errors'];
        if (errors is Map<String, dynamic> && errors.isNotEmpty) {
          final firstError = errors.values.first;
          if (firstError is List && firstError.isNotEmpty) {
            return firstError.first.toString();
          }
          return firstError.toString();
        } else if (errors is List && errors.isNotEmpty) {
          return errors.first.toString();
        }
      }
      if (errorData.containsKey('message')) {
        return errorData['message'].toString();
      }
    } else if (errorData is List && errorData.isNotEmpty) {
      return errorData.first.toString();
    } else if (errorData is String) {
      return errorData;
    }

    return 'An unexpected error occurred';
  }
}
