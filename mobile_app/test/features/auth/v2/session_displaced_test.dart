import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(ApiMobileAuthRepository, List<String>, MobileAuthSessionStorage)>
      make(http.Response Function() answer) async {
    final storage = MobileAuthSessionStorage();
    final repo = ApiMobileAuthRepository(
      apiClient: ApiClient(
        baseUrl: 'http://test.invalid/api/v1/mobile',
        httpClient: MockClient((_) async => answer()),
      ),
      sessionStorage: storage,
    );
    final events = <String>[];
    repo.onSessionDisplaced = (_) => events.add('displaced');
    repo.onSessionRevoked = (_) => events.add('revoked');
    await storage.saveSession(MobileAuthSession(
      user: const MobileAuthUser(id: 'u1'),
      accessToken: 'a',
      refreshToken: 'r',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    ));
    return (repo, events, storage);
  }

  http.Response json(int s, Object b) => http.Response(jsonEncode(b), s,
      headers: {'content-type': 'application/json'});

  test('401 session_displaced on sync: displaced notice, then revoked',
      () async {
    final (repo, events, storage) = await make(() => json(401, {
          'error': {'code': 'session_displaced'}
        }));
    final session = (await storage.readSession())!;
    await repo.syncSession(session);
    expect(events, ['displaced', 'revoked']);
    expect(await storage.readSession(), isNull);
  });

  test('a plain 401 is just revoked (no displaced notice)', () async {
    final (repo, events, storage) = await make(() => json(401, {
          'error': {'code': 'invalid_token'}
        }));
    await repo.syncSession((await storage.readSession())!);
    expect(events, ['revoked']);
  });

  test('offline/5xx never ends the session', () async {
    final (repo, events, storage) =
        await make(() => http.Response('boom', 503));
    await repo.syncSession((await storage.readSession())!);
    expect(events, isEmpty);
    expect(await storage.readSession(), isNotNull);
  });
}
