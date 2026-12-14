import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/api/retry_after.dart';

void main() {
  test('real backend shape: details[{field:retryAfterSeconds,message:"56"}]',
      () {
    expect(
        retryAfterSecondsFromError({
          'code': 'rate_limited',
          'message': 'Try again later.',
          'details': [
            {'field': 'retryAfterSeconds', 'message': '56'}
          ]
        }),
        56);
  });
  test('fixture shape and junk', () {
    expect(retryAfterSecondsFromError({'retryAfterSeconds': 42}), 42);
    expect(retryAfterSecondsFromError({'retryAfterSeconds': 0}), isNull);
    expect(
        retryAfterSecondsFromError({
          'details': [
            {'field': 'retryAfterSeconds', 'message': 'soon'}
          ]
        }),
        isNull);
    expect(retryAfterSecondsFromError({'details': []}), isNull);
  });
}
