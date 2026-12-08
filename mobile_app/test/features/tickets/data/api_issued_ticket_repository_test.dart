import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/tickets/data/api_issued_ticket_repository.dart';

/// Staging regression: the ingress did not expose GET /tickets and answered
/// 404. The list endpoint must surface that as "service unavailable", never as
/// "ticket not found" and never as an empty ticket list. Detail and QR keep
/// their missing-ticket semantics.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ApiIssuedTicketRepository> repositoryWith(
    Future<http.Response> Function(http.Request request) handler,
  ) async {
    final storage = MobileAuthSessionStorage();
    await storage.saveSession(
      MobileAuthSession(
        user: const MobileAuthUser(id: 'user-1', phone: '+77071234567'),
        phone: '+77071234567',
        accessToken: 'access',
        refreshToken: 'refresh',
        tokenType: 'bearer',
        verifiedAt: DateTime.parse('2026-12-01T00:00:00Z'),
      ),
    );
    return ApiIssuedTicketRepository(
      apiClient: ApiClient(
        baseUrl: 'http://example.com',
        httpClient: MockClient(handler),
      ),
      sessionStorage: storage,
    );
  }

  http.Response json(Object body, int status) => http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json'},
      );

  test('200 with no items is a successful empty list', () async {
    final repository =
        await repositoryWith((_) async => json({'items': <Object>[]}, 200));

    expect(await repository.listIssuedTickets(), isEmpty);
  });

  test('list 404 (route missing at ingress) is an unavailable error', () async {
    final repository = await repositoryWith(
      (_) async => http.Response('<html>404 Not Found</html>', 404),
    );

    await expectLater(
      repository.listIssuedTickets(),
      throwsA(
        isA<IssuedTicketApiException>()
            .having((e) => e.message, 'message', isNot('Билет не найден.'))
            .having((e) => e.message, 'message', contains('недоступен')),
      ),
    );
  });

  test('list 500 is a retryable error, not an empty list', () async {
    final repository =
        await repositoryWith((_) async => http.Response('boom', 500));

    await expectLater(
      repository.listIssuedTickets(),
      throwsA(isA<IssuedTicketApiException>()),
    );
  });

  test('detail 404 keeps missing-ticket semantics', () async {
    final repository = await repositoryWith((_) async => json({}, 404));

    await expectLater(
      repository.getIssuedTicket('missing'),
      throwsA(
        isA<IssuedTicketApiException>()
            .having((e) => e.message, 'message', 'Билет не найден.'),
      ),
    );
  });

  test('QR 404 keeps typed ticket_qr_unavailable semantics', () async {
    final repository = await repositoryWith(
      (_) async => json({
        'error': {'code': 'ticket_qr_unavailable'},
      }, 404),
    );

    await expectLater(
      repository.getIssuedTicketQrPayload('t-1'),
      throwsA(
        isA<IssuedTicketApiException>().having(
          (e) => e.message,
          'message',
          'QR-код для этого билета пока недоступен.',
        ),
      ),
    );
  });
}
