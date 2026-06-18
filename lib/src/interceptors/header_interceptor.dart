import 'dart:async';
import '../high_q_dio_exports.dart';

/// Injects base request headers. Auth headers are handled by [DioRefreshInterceptor].
class HeaderInterceptor extends Interceptor {
  final FutureOr<String?> Function()? languageProvider;

  HeaderInterceptor({this.languageProvider});

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final language = languageProvider != null
        ? await languageProvider!()
        : null;

    options.headers.addAll({
      'Accept': 'application/json',
      'Accept-Language': language ?? 'ar',
    });

    handler.next(options);
  }
}
