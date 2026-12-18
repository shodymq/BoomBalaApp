import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

// B4-SYNC-01: the Adult CT backend admits only GET /auth/me. Any other
// /auth/* path answers 404 auth_method_unavailable, so syncSession must use
// /auth/me exactly (no fallback, no alias).

class _Secure implements FlutterSecureStorage {
  final data = <String, String>{};
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    if (i.memberName == #write) {
      data[a[#key] as String] = a[#value] as String;
      return Future<void>.value();
    }
    if (i.memberName == #read) {
      return Future<String?>.value(data[a[#key] as String]);
    }
    if (i.memberName == #delete) {
      data.remove(a[#key] as String);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

http.Response _j(int c, Object b) => http.Response(jsonEncode(b), c,
    headers: {'content-type': 'application/json'});

MobileAuthSession _saved() => MobileAuthSession(
      user: const MobileAuthUser(id: 'u1', phone: '+7000'),
      phone: '+7000',
      accessToken: 'acc',
      refreshToken: 'ref',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    );

Map<String, Object?> _tokens() => {
      'access_token': 'acc2',
      'refresh_token': 'ref2',
      'token_type': 'bearer',
      'expires_in_seconds': 900,
      'refresh_expires_in_seconds': 86400,
      'user': {'id': 'u1', 'phone': '+7000'},
    };

Future<
    ({
      ApiMobileAuthRepository repo,
      MobileAuthSessionStorage st,
      List<String> paths
    })> _setup(Future<http.Response> Function(http.Request) h) async {
  final paths = <String>[];
  final st = MobileAuthSessionStorage(
      secureStorage: _Secure(), allowMemoryFallback: false);
  await st.saveSession(_saved());
  final repo = ApiMobileAuthRepository(
    apiClient: ApiClient(
      baseUrl: 'http://x/api/v1/mobile',
      httpClient: MockClient((r) {
        paths.add('${r.method} ${r.url.path}');
        // Adult CT contract: everything but /auth/me, /auth/refresh is 404.
        return h(r);
      }),
    ),
    sessionStorage: st,
  );
  return (repo: repo, st: st, paths: paths);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('saved session: 200 on GET /auth/me refreshes cache, one request',
      () async {
    final t = await _setup((r) async {
      if (r.method == 'GET' && r.url.path == '/api/v1/mobile/auth/me') {
        expect(r.headers['Authorization'], 'Bearer acc');
        return _j(200, {
          'id': 'u1',
          'phone': '+7000',
          'authState': {'phoneVerified': true},
        });
      }
      return _j(404, {'detail': 'auth_method_unavailable'});
    });
    final res = await t.repo.syncSession(_saved());
    expect(res, isA<Success<MobileAuthSession?>>());
    expect((res as Success<MobileAuthSession?>).data, isNotNull);
    expect(t.paths, ['GET /api/v1/mobile/auth/me']);
  });

  test('expired access token: 401 on /auth/me -> exactly one refresh',
      () async {
    final t = await _setup((r) async {
      if (r.url.path == '/api/v1/mobile/auth/me') return _j(401, {});
      if (r.url.path == '/api/v1/mobile/auth/refresh') {
        return _j(200, _tokens());
      }
      return _j(404, {'detail': 'auth_method_unavailable'});
    });
    final res = await t.repo.syncSession(_saved());
    final s = (res as Success<MobileAuthSession?>).data!;
    expect(s.accessToken, 'acc2');
    expect(s.refreshToken, 'ref2');
    expect(t.paths, [
      'GET /api/v1/mobile/auth/me',
      'POST /api/v1/mobile/auth/refresh',
    ]);
    expect(t.paths.where((p) => p.contains('current-user')), isEmpty);
  });

  test('transport failure keeps the saved session', () async {
    final t = await _setup((r) async => throw http.ClientException('down'));
    final res = await t.repo.syncSession(_saved());
    expect(res, isA<Failure<MobileAuthSession?>>());
    expect(t.st.resolveCurrent(_saved()), isNotNull);
  });
}
