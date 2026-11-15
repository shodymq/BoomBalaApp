import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';

class _MemoryStorage extends MobileAuthSessionStorage {
  MobileAuthSession? session;

  @override
  Future<MobileAuthSession?> readSession() async => session;

  @override
  Future<void> saveSession(MobileAuthSession value) async => session = value;

  @override
  Future<void> clearSession() async => session = null;
}

void main() {
  HttpServer? server;
  var status = 200;
  Map<String, dynamic>? lastBody;

  setUpAll(() {
    HttpOverrides.global = null;
  });

  setUp(() async {
    status = 200;
    lastBody = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server!.listen((request) async {
      if (request.uri.path != '/api/v1/mobile/auth/dev-login') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      lastBody = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      if (status == 200) {
        request.response.write(jsonEncode({
          'access_token': 'access-dev',
          'refresh_token': 'refresh-dev',
          'token_type': 'bearer',
          'expires_in_seconds': 1800,
          'refresh_expires_in_seconds': 1209600,
          'user': {
            'id': 'user-1',
            'phone': '+77770000001',
            'email': null,
            'firstName': null,
            'lastName': null,
            'avatarUrl': null,
            'onboardingCompleted': true,
            'onboardingCompletedAt': null,
            'privacyConsentAt': null,
            'privacyConsentVersion': null,
          },
        }));
      } else {
        request.response.write(jsonEncode({'error': {'code': 'dev_login_invalid'}}));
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

  test('a valid one-time credential stores an ordinary MobileSession and sends the three fields', () async {
    final storage = _MemoryStorage();
    final result = await repo(storage).signInWithDevCredential(
      phone: '+77770000001',
      verificationId: 'dev_abc',
      credential: 'cred-once',
    );

    expect(result, isA<Success<MobileAuthSession>>());
    expect(storage.session?.accessToken, 'access-dev');
    expect(storage.session?.refreshToken, 'refresh-dev');
    expect(lastBody, {'phone': '+77770000001', 'verification_id': 'dev_abc', 'credential': 'cred-once'});
  });

  test('a rejected credential returns a failure and stores no session', () async {
    status = 401;
    final storage = _MemoryStorage();
    final result = await repo(storage).signInWithDevCredential(
      phone: '+77770000001',
      verificationId: 'dev_abc',
      credential: 'wrong',
    );

    expect(result, isA<Failure<MobileAuthSession>>());
    expect((result as Failure<MobileAuthSession>).message, contains('Недействительный credential'));
    expect(storage.session, isNull);
  });

  test('a disabled or unavailable local login is reported as unavailable, not as a session', () async {
    status = 404;
    final storage = _MemoryStorage();
    final result = await repo(storage).signInWithDevCredential(
      phone: '+77770000001',
      verificationId: 'dev_abc',
      credential: 'cred',
    );

    expect(result, isA<Failure<MobileAuthSession>>());
    expect((result as Failure<MobileAuthSession>).message, contains('недоступен'));
    expect(storage.session, isNull);
  });
}
