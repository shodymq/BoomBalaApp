import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_session_recovery.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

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

MobileAuthSession _session({
  required String userId,
  required String access,
  required String refresh,
}) =>
    MobileAuthSession(
      user: MobileAuthUser(id: userId, phone: '+7777000000$userId'),
      phone: '+7777000000$userId',
      accessToken: access,
      refreshToken: refresh,
      tokenType: 'bearer',
      verifiedAt: DateTime(2099, 5, 10),
    );

http.Response _userJson(String userId) => http.Response(
      '{"id":"$userId","phone":"+7777000000$userId","email":null,"firstName":"Р$userId",'
      '"lastName":"Тест","avatarUrl":null,"onboardingCompleted":true,"onboardingCompletedAt":null,'
      '"privacyConsentAt":null,"privacyConsentVersion":null}',
      200,
      headers: {'content-type': 'application/json'},
    );

void main() {
  test('syncSession keeps a token pair rotated during the sync instead of writing back the launch copy', () async {
    // The launch-time snapshot still holds r1; a concurrent recovery already rotated the stored pair to r2.
    final storage = _MemoryStorage(_session(userId: '1', access: 'access-new', refresh: 'r2'));
    final repository = ApiMobileAuthRepository(
      apiClient: ApiClient(
        baseUrl: 'https://api.test/api/v1/mobile',
        httpClient: MockClient((request) async {
          expect(request.url.path, endsWith('/auth/current-user'));
          return _userJson('1');
        }),
      ),
      sessionStorage: storage,
    );

    final launchSnapshot = _session(userId: '1', access: 'access-old', refresh: 'r1');
    final result = await repository.syncSession(launchSnapshot);

    expect(result, isA<Success<MobileAuthSession?>>());
    expect(storage.session?.refreshToken, 'r2', reason: 'the rotated pair must survive the sync');
    expect(storage.session?.accessToken, 'access-new');
    expect(storage.session?.user?.id, '1');
  });

  test('after a logout and a login as another parent, a stale 401 gets the new parent token and no refresh', () async {
    final storage = _MemoryStorage(_session(userId: '2', access: 'access-b', refresh: 'r-b'));
    var refreshCalls = 0;
    final recovery = MobileSessionRecovery(
      sessionStorage: storage,
      refresh: (_) async {
        refreshCalls += 1;
        return const ApiClientResponse(statusCode: 401, data: null);
      },
    );

    // The request was built with parent A's header before the switch.
    final header = await recovery.recover('Bearer access-a');

    expect(header, 'Bearer access-b', reason: 'parent B must not reuse parent A tokens');
    expect(refreshCalls, 0);
    expect(storage.session?.user?.id, '2');
  });
}
