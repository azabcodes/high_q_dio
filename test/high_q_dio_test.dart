import 'package:flutter_test/flutter_test.dart';
import 'package:high_q_dio/high_q_dio.dart';

void main() {
  test('StatusCode defaultRetryableStatuses contains status502BadGateway', () {
    expect(
      StatusCode.defaultRetryableStatuses.contains(StatusCode.status502BadGateway),
      true,
    );
  });
}
