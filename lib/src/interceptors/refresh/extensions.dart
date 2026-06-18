import '../../high_q_dio_exports.dart';

/// Extension providing type-safe getters and setters on Dio's [RequestOptions].
extension RequestOptionsRefreshX on RequestOptions {
  RequestDataFactory? get recreateDataFactory =>
      extra[DioRefreshKeys.recreateData] as RequestDataFactory?;

  RequestOptions applyRecreateDataFactory(RequestDataFactory? factory) {
    extra[DioRefreshKeys.recreateData] = factory;
    return this;
  }

  bool get skipRefresh => extra[DioRefreshKeys.skipRefresh] == true;
  bool get noRetry => extra[DioRefreshKeys.noRetry] == true;
  int get retryCount => extra[DioRefreshKeys.retryCount] as int? ?? 0;
  bool get fromRetry => extra[DioRefreshKeys.fromRetry] == true;
  bool get disableAuth => extra[DioRefreshKeys.disableAuth] == true;
}

/// Extension providing type-safe setters on Dio's request builder [Options] facilitating fluid fluent chaining.
extension OptionsRefreshX on Options {
  Options applyRecreateDataFactory(RequestDataFactory? factory) {
    extra ??= <String, dynamic>{};
    extra![DioRefreshKeys.recreateData] = factory;
    return this;
  }

  Options applyDisableAuth(bool disable) {
    extra ??= <String, dynamic>{};
    extra![DioRefreshKeys.disableAuth] = disable;
    return this;
  }
}
