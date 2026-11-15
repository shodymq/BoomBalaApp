import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

/// Keeps the session in memory. Refresh tokens are single-use, like the backend's.
class _MemoryStorage extends MobileAuthSessionStorage {
  _MemoryStorage(this.session);

  MobileAuthSession? session;

  @override
  Future<MobileAuthSession?> readSession() async => session;

  @override
  Future<void> saveSession(MobileAuthSession value) async => session = value;

  @override
  Future<void> clearSession() async => session = null;
}

MobileAuthSession _session(String refreshToken) => MobileAuthSession(
      user: const MobileAuthUser(id: 'user-1', phone: '+77770000001'),
      phone: '+77770000001',
      accessToken: 'access-old',
      refreshToken: refreshToken,
      tokenType: 'bearer',
      verifiedAt: DateTime(2099, 5, 10),
    );

void main() {
  HttpServer? server;
  var refreshCalls = 0;
  var usedTokens = <String>{};

  setUpAll(() {
    HttpOverrides.global = null;
  });

  setUp(() async {
    refreshCalls = 0;
    usedTokens = <String>{};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server!.listen((request) async {
      if (request.uri.path != '/api/v1/mobile/auth/refresh') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      refreshCalls += 1;
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
      final token = body['refresh_token'] as String;
      // Give concurrent callers time to overlap, as a real network does.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (token == 'r1' && !usedTokens.contains(token)) {
        usedTokens.add(token);
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'access_token': 'access-new',
          'refresh_token': 'r2',
          'token_type': 'bearer',
          'expires_in_seconds': 1800,
          'refresh_expires_in_seconds': 1209600,
          'user': {
            'id': 'user-1',
            'phone': '+77770000001',
            'email': null,
            'firstName': 'Тест',
            'lastName': 'Родитель',
            'avatarUrl': null,
            'onboardingCompleted': true,
            'onboardingCompletedAt': null,
            'privacyConsentAt': null,
            'privacyConsentVersion': null,
          },
        }));
      } else {
        request.response.statusCode = 401;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'error': {'code': 'refresh_token_invalid'}}));
      }
      await request.response.close();
    });
  });

  tearDown(() async {
    await server?.close(force: true);
    server = null;
  });

  ApiMobileAuthRepository repo(_MemoryStorage storage) => ApiMobileAuthRepository(
        apiClient: ApiClient(baseUrl: 'http://127.0.0.1:${server!.port}/api/v1/mobile'),
        sessionStorage: storage,
      );

  test('two concurrent refreshes spend the refresh token once and both succeed', () async {
    final storage = _MemoryStorage(_session('r1'));
    final auth = repo(storage);

    final results = await Future.wait([auth.refreshSession('r1'), auth.refreshSession('r1')]);

    expect(refreshCalls, 1, reason: 'one refresh request must reach the server');
    expect(results.every((r) => r is Success<MobileAuthSession>), isTrue);
    expect(storage.session?.refreshToken, 'r2');
  });

  test('a stale refresh that fails after another caller rotated the token keeps the new session', () async {
    final storage = _MemoryStorage(_session('r2'));
    final auth = repo(storage);

    final result = await auth.refreshSession('r1');

    expect(result, isA<Success<MobileAuthSession>>());
    expect((result as Success<MobileAuthSession>).data.refreshToken, 'r2');
    expect(storage.session, isNotNull, reason: 'the session must not be cleared');
  });

  test('a refresh token that is still stored and rejected does clear the session', () async {
    final storage = _MemoryStorage(_session('revoked'));
    final auth = repo(storage);

    final result = await auth.refreshSession('revoked');

    expect(result, isA<Failure<MobileAuthSession>>());
    expect(storage.session, isNull);
  });
}
