import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/requests/data/api_birthday_availability_repository.dart';

void main() {
  test('counts free room and time slots by day for the requested branch',
      () async {
    final repository = ApiBirthdayAvailabilityRepository(ApiClient(
      baseUrl: 'https://example.com/api/v1/mobile',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/api/v1/public/availability');
        expect(request.url.queryParameters,
            {'branchId': 'branch-1', 'month': '2026-12'});
        return http.Response(
            jsonEncode({
              'availability': [
                {'date': '2026-12-21', 'status': 'free'},
                {'date': '2026-12-21', 'status': 'busy'},
                {'date': '2026-12-21', 'status': 'free'},
                {'date': '2026-12-22', 'status': 'busy'},
              ],
            }),
            200);
      }),
    ));
    expect(await repository.freeSlotsByDay('branch-1', DateTime(2026, 12)), {
      DateTime(2026, 12, 21): 2,
      DateTime(2026, 12, 22): 0,
    });
  });

  test('does not report free slots when availability fails', () async {
    final repository = ApiBirthdayAvailabilityRepository(ApiClient(
      baseUrl: 'https://example.com/api/v1/mobile',
      httpClient: MockClient((_) async => http.Response('{}', 503)),
    ));
    await expectLater(repository.freeSlotsByDay('branch-1', DateTime(2026, 12)),
        throwsStateError);
  });
}
