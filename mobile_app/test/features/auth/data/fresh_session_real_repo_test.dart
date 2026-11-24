import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

/// Real ApiMobileAuthRepository + real MobileAuthSessionStorage; only the
/// network (MockClient) and the platform keychain are fakes.
class _Mem implements FlutterSecureStorage {
  final data = <String, String>{};
  bool hangWrites = false;
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    if (i.memberName == #write) {
      if (hangWrites) return Completer<void>().future;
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

MobileAuthSession _s(String r, {String user = 'A', bool expired = true}) =>
    MobileAuthSession(
      user: MobileAuthUser(id: user, phone: '+7'),
      phone: '+7',
      accessToken: 'acc-$r',
      refreshToken: r,
      tokenType: 'bearer',
      accessExpiresAt: DateTime.now().add(
        expired ? const Duration(minutes: -5) : const Duration(minutes: 20),
      ),
      verifiedAt: DateTime(2026, 1, 1),
    );

class _Net {
  final used = <String>[];
  Duration delay = Duration.zero;
  String mode = 'ok'; // ok | 401 | offline | 500
  http.Response _tokens(String t) => http.Response(
        jsonEncode({
          'access_token': 'acc-$t-rot',
          'refresh_token': '$t-rot',
          'token_type': 'bearer',
          'expires_in_seconds': 1800,
          'refresh_expires_in_seconds': 86400,
          'user': {'id': 'A', 'phone': '+7'},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
  Future<http.Response> handle(http.Request r) async {
    if (!r.url.path.endsWith('/auth/refresh')) return http.Response('', 404);
    final t = (jsonDecode(r.body) as Map)['refresh_token'] as String;
    used.add(t);
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    switch (mode) {
      case '401':
        return http.Response('{}', 401,
            headers: {'content-type': 'application/json'});
      case '500':
        return http.Response('{}', 500);
      case 'offline':
        throw http.ClientException('offline');
      default:
        return _tokens(t);
    }
  }
}

({
  MobileAuthSessionStorage st,
  ApiMobileAuthRepository repo,
  _Net net,
  _Mem mem
}) _rig() {
  final mem = _Mem();
  final st = MobileAuthSessionStorage(
    secureStorage: mem,
    allowMemoryFallback: false,
    platformTimeout: const Duration(milliseconds: 40),
    retryDelays: const [],
  );
  final net = _Net();
  final repo = ApiMobileAuthRepository(
    apiClient:
        ApiClient(baseUrl: 'http://x/api', httpClient: MockClient(net.handle)),
    sessionStorage: st,
  );
  // Exactly what ServiceRegistry.bootstrap wires.
  st.freshnessRefresher = (s) async {
    await repo.refreshSession(s.refreshToken);
  };
  return (st: st, repo: repo, net: net, mem: mem);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('parallel readFreshSession: ONE refresh request, same new session',
      () async {
    final r = _rig();
    await r.st.saveSession(_s('old'));
    r.net.delay = const Duration(milliseconds: 40);
    final out =
        await Future.wait(List.generate(5, (_) => r.st.readFreshSession()));
    expect(r.net.used, ['old']);
    for (final s in out) {
      expect(s!.refreshToken, 'old-rot');
    }
    expect((await r.st.readSession())!.refreshToken, 'old-rot');
  });

  test('second expiry rotates again from the NEW token, never the old one',
      () async {
    final r = _rig();
    await r.st.saveSession(_s('t0'));
    await r.st.readFreshSession(); // t0 -> t0-rot (valid 30 min)
    // Force the stored session to look expired again.
    await r.st.saveSession(_s('t0-rot'));
    await r.st.readFreshSession();
    expect(r.net.used, ['t0', 't0-rot']);
  });

  test('logout during refresh: caller gets null, nothing is resurrected',
      () async {
    final r = _rig();
    await r.st.saveSession(_s('old'));
    r.net.delay = const Duration(milliseconds: 50);
    final f = r.st.readFreshSession();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await r.st.clearSession();
    expect(await f, isNull);
    expect(await r.st.readSession(), isNull);
    expect(r.mem.data, isEmpty);
  });

  test('account A -> B during refresh: A\'s request never receives B\'s token',
      () async {
    final r = _rig();
    await r.st.saveSession(_s('A1', user: 'A'));
    r.net.delay = const Duration(milliseconds: 50);
    final fA = r.st.readFreshSession(); // started under A
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await r.st.saveSession(_s('B1', user: 'B', expired: false)); // B signs in
    final got = await fA;
    expect(got, isNull, reason: 'A-initiated read returned ${got?.user?.id}');
    final cur = await r.st.readSession();
    expect(cur!.user!.id, 'B');
    expect(cur.refreshToken, 'B1');
    expect(r.mem.data.values.single, contains('B1'));
  });

  test('revoked refresh token (401): signed out once, no retry loop', () async {
    final r = _rig();
    await r.st.saveSession(_s('old'));
    r.net.mode = '401';
    expect(await r.st.readFreshSession(), isNull);
    expect(r.net.used, ['old']); // exactly one request
    expect(await r.st.readFreshSession(), isNull);
    expect(r.net.used, ['old']); // nothing to refresh anymore
  });

  test('network loss: no logout, session kept, bounded requests', () async {
    final r = _rig();
    await r.st.saveSession(_s('old'));
    r.net.mode = 'offline';
    final s = await r.st.readFreshSession();
    expect(s!.refreshToken, 'old'); // stored session returned, request proceeds
    expect(r.net.used, ['old']);
    expect((await r.st.readSession())!.refreshToken, 'old'); // not cleared
    r.net.mode = '500';
    await r.st.readFreshSession();
    expect((await r.st.readSession())!.refreshToken, 'old');
    expect(r.net.used.length, 2); // one attempt per call, no loops
    r.net.mode = 'ok';
    expect((await r.st.readFreshSession())!.refreshToken, 'old-rot');
  });

  test(
      'secure storage failure after rotation: new token kept in memory, old '
      'one not re-sent', () async {
    final r = _rig();
    await r.st.saveSession(_s('old'));
    r.mem.hangWrites = true;
    final s1 = await r.st.readFreshSession();
    expect(s1!.refreshToken, 'old-rot'); // fresh session usable in-process
    expect(r.net.used, ['old']);
    // Rotated session is already valid for 30 min: no further refresh.
    final s2 = await r.st.readFreshSession();
    expect(s2!.refreshToken, 'old-rot');
    expect(r.net.used, ['old']);
    r.mem.hangWrites = false;
    await r.st.readSession(); // storage recovered: re-persisted
    expect(r.mem.data.values.single, contains('old-rot'));
  });
}
