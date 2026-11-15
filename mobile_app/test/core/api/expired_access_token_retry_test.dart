import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_session_recovery.dart';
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

MobileAuthSession _session({String access = 'old', String refresh = 'r1'}) => MobileAuthSession(
      user: const MobileAuthUser(id: 'user-1', phone: '+77770000001'),
      phone: '+77770000001',
      accessToken: access,
      refreshToken: refresh,
      tokenType: 'bearer',
      verifiedAt: DateTime(2099, 5, 10),
    );

http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _tokens(String access, String refresh) => {
      'access_token': access,
      'refresh_token': refresh,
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
    };

/// Accepts only the current access token on `/children`, and one refresh token on `/auth/refresh`.
class _Backend {
  _Backend({this.refreshToken = 'r1', this.refreshFails = false});

  final String accessToken = 'new';
  String refreshToken;
  bool refreshFails;
  int refreshCalls = 0;
  int childrenCalls = 0;

  Future<http.Response> handle(http.Request request) async {
    if (request.url.path.endsWith('/auth/refresh')) {
      refreshCalls += 1;
      // Let concurrent callers overlap, as a real network does.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final token = (jsonDecode(request.body) as Map<String, dynamic>)['refresh_token'];
      if (refreshFails || token != refreshToken) {
        return _json(401, {'error': {'code': 'refresh_token_invalid'}});
      }
      refreshToken = 'r2';
      return _json(200, _tokens(accessToken, refreshToken));
    }
    childrenCalls += 1;
    if (request.headers['Authorization'] != 'Bearer $accessToken') {
      return _json(401, {'error': {'code': 'access_token_expired'}});
    }
    return _json(200, {'items': <Object>[]});
  }
}

/// Mirrors what the app builds: the session is read once per call and its header passed as `headers`.
ApiClient _client(_Backend backend, MobileSessionRecovery recovery) {
  return ApiClient(
    baseUrl: 'https://api.test/api/v1/mobile',
    httpClient: MockClient((request) => backend.handle(request)),
    onUnauthorized: recovery.recover,
  );
}

MobileSessionRecovery _recovery(_Backend backend, _MemoryStorage storage) {
  return MobileSessionRecovery(
    sessionStorage: storage,
    refresh: (token) async {
      final response = await backend.handle(
        http.Request('POST', Uri.parse('https://api.test/api/v1/mobile/auth/refresh'))
          ..body = jsonEncode({'refresh_token': token}),
      );
      return ApiClientResponse(statusCode: response.statusCode, data: jsonDecode(response.body));
    },
  );
}

void main() {
  test('an expired access token is refreshed and the request is repeated once with the new token', () async {
    final storage = _MemoryStorage(_session());
    final backend = _Backend();
    final client = _client(backend, _recovery(backend, storage));

    final response = await client.getJson(
      '/children',
      headers: {'Authorization': 'Bearer old'},
    );

    expect(response.statusCode, 200);
    expect(backend.refreshCalls, 1);
    expect(backend.childrenCalls, 2, reason: 'the stale call, then exactly one retry');
    expect(storage.session?.accessToken, 'new');
    expect(storage.session?.refreshToken, 'r2');
  });

  test('parallel calls with the same expired token share one refresh and all succeed', () async {
    final storage = _MemoryStorage(_session());
    final backend = _Backend();
    final client = _client(backend, _recovery(backend, storage));

    final responses = await Future.wait(
      List.generate(
        5,
        (_) => client.getJson('/children', headers: {'Authorization': 'Bearer old'}),
      ),
    );

    expect(responses.map((r) => r.statusCode), everyElement(200));
    expect(backend.refreshCalls, 1, reason: 'refresh tokens are single-use');
    expect(storage.session?.refreshToken, 'r2');
  });

  test('a call that was already retried with a newer token does not spend the refresh token again', () async {
    final storage = _MemoryStorage(_session(access: 'new', refresh: 'r2'));
    final backend = _Backend(refreshToken: 'r2');
    final client = _client(backend, _recovery(backend, storage));

    // The request still carries the token that another caller has already replaced.
    final response = await client.getJson('/children', headers: {'Authorization': 'Bearer old'});

    expect(response.statusCode, 200);
    expect(backend.refreshCalls, 0);
  });

  test('a revoked session is cleared and the 401 is returned without a retry loop', () async {
    final storage = _MemoryStorage(_session());
    final backend = _Backend(refreshFails: true);
    final client = _client(backend, _recovery(backend, storage));

    final response = await client.getJson('/children', headers: {'Authorization': 'Bearer old'});

    expect(response.statusCode, 401);
    expect(backend.refreshCalls, 1);
    expect(backend.childrenCalls, 1, reason: 'no retry without a fresh token');
    expect(storage.session, isNull, reason: 'the app must ask for sign-in');
  });

  test('a network failure during refresh keeps the session and returns the 401', () async {
    final storage = _MemoryStorage(_session());
    final recovery = MobileSessionRecovery(
      sessionStorage: storage,
      refresh: (_) async => throw http.ClientException('offline'),
    );
    final backend = _Backend();
    final client = _client(backend, recovery);

    final response = await client.getJson('/children', headers: {'Authorization': 'Bearer old'});

    expect(response.statusCode, 401);
    expect(storage.session?.refreshToken, 'r1', reason: 'a network error must not log the parent out');
  });

  test('a logout that happens during the refresh is not undone by the refreshed tokens', () async {
    final storage = _MemoryStorage(_session());
    final backend = _Backend();
    final recovery = MobileSessionRecovery(
      sessionStorage: storage,
      refresh: (token) async {
        // The parent logs out while the refresh request is still in flight.
        await storage.clearSession();
        return ApiClientResponse(statusCode: 200, data: _tokens('new', 'r2'));
      },
    );
    final client = _client(backend, recovery);

    final response = await client.getJson('/children', headers: {'Authorization': 'Bearer old'});

    expect(response.statusCode, 401);
    expect(storage.session, isNull, reason: 'the refreshed session must not be stored after logout');
  });

  test('requests without a bearer token never trigger a refresh', () async {
    final storage = _MemoryStorage(_session());
    final backend = _Backend();
    final client = _client(backend, _recovery(backend, storage));

    final response = await client.getJson('/children');

    expect(response.statusCode, 401);
    expect(backend.refreshCalls, 0);
  });
}
