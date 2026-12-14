import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/requests/data/lead_error_message.dart';

void main() {
  test('intake switch off and rate limit get specific messages', () {
    expect(
      leadErrorMessage(503, {
        'error': {'code': 'lead_intake_disabled'},
      }),
      contains('Позвоните'),
    );
    expect(leadErrorMessage(429, null), contains('позже'));
  });

  test('other errors keep the caller fallback', () {
    expect(
        leadErrorMessage(422, {
          'error': {'code': 'validation_error'}
        }),
        isNull);
    expect(leadErrorMessage(500, null), isNull);
  });
}
