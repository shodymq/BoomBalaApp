import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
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

/// Secure storage whose write behaviour can be flipped at runtime.
class _Secure implements FlutterSecureStorage {
  final data = <String, String>{};
  String writeMode = 'ok'; // ok | hang | platform
  String deleteMode = 'ok';
  Completer<void>? writeGate; // when set, writes wait for it
  int writes = 0;
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    if (i.memberName == #write) {
      writes++;
      if (writeGate != null) {
        final key = a[#key] as String;
        final v = a[#value] as String;
        return writeGate!.future.then((_) => data[key] = v);
      }
      if (writeMode == 'hang') return Completer<void>().future;
      if (writeMode == 'platform') {
        throw PlatformException(code: 'keychain');
      }
      data[a[#key] as String] = a[#value] as String;
      return Future<void>.value();
    }
    if (i.memberName == #read) {
      return Future<String?>.value(data[a[#key] as String]);
    }
    if (i.memberName == #delete) {
      if (deleteMode == 'hang') return Completer<void>().future;
      data.remove(a[#key] as String);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

MobileAuthSession _sess(String refresh, {String user = 'u1', DateTime? at}) =>
    MobileAuthSession(
      user: MobileAuthUser(id: user, phone: '+7000'),
      phone: '+7000',
      accessToken: 'acc-$refresh',
      refreshToken: refresh,
      tokenType: 'bearer',
      verifiedAt: at ?? DateTime(2026, 1, 1),
    );

MobileAuthSessionStorage _store(_Secure f) => MobileAuthSessionStorage(
      secureStorage: f,
      allowMemoryFallback: false,
      platformTimeout: const Duration(milliseconds: 20),
      retryDelays: const [Duration(milliseconds: 2), Duration(milliseconds: 2)],
    );

Map<String, dynamic> _tokens(String refresh, {String user = 'u1'}) => {
      'access_token': 'acc-$refresh',
      'refresh_token': refresh,
      'token_type': 'bearer',
      'expires_in_seconds': 900,
      'refresh_expires_in_seconds': 86400,
      'user': {'id': user, 'phone': '+7000'},
    };

http.Response _j(int c, Object b) => http.Response(jsonEncode(b), c,
    headers: {'content-type': 'application/json'});

/// Backend double: access tokens are always expired (401 on current-user);
/// each refresh token is accepted ONCE and rotated to the next one.
class _Backend {
  _Backend(this.chain);
  final Map<String, String> chain; // old -> new
  final used = <String>[];
  final Set<String> burned = {};
  Duration refreshDelay = Duration.zero;
  int refreshCalls = 0;

  Future<http.Response> handle(http.Request r) async {
    if (r.url.path.endsWith('/auth/current-user')) return _j(401, {});
    if (r.url.path.endsWith('/auth/refresh')) {
      refreshCalls++;
      final t = (jsonDecode(r.body) as Map)['refresh_token'] as String;
      used.add(t);
      if (refreshDelay > Duration.zero) {
        await Future<void>.delayed(refreshDelay);
      }
      if (burned.contains(t) || !chain.containsKey(t)) return _j(401, {});
      burned.add(t);
      return _j(200, _tokens(chain[t]!));
    }
    if (r.url.path.endsWith('/auth/logout')) return http.Response('', 204);
    return http.Response('', 404);
  }
}

ApiMobileAuthRepository _repo(MobileAuthSessionStorage s, _Backend b) =>
    ApiMobileAuthRepository(
      apiClient:
          ApiClient(baseUrl: 'http://x/api', httpClient: MockClient(b.handle)),
      sessionStorage: s,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('MAIN: failed save of the rotated token never re-sends the old one',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final be = _Backend({'old': 'new', 'new': 'newer'});
    final repo = _repo(st, be);
    final controllerHeld = _sess('old'); // MobileAuthController._session

    f.writeMode = 'hang'; // secure storage fails after rotation
    final r1 = await repo.syncSession(controllerHeld);
    expect(r1, isA<Failure<MobileAuthSession?>>()); // honest: not durable

    // Second sync with the SAME stale object the controller still holds.
    final r2 = await repo.syncSession(controllerHeld);
    expect(be.used, ['old', 'new']); // 'old' was sent exactly once
    expect(be.used.where((t) => t == 'old').length, 1);
    // r2 rotated new->newer; storage still failing -> honest Failure,
    // but the process session is intact and NOT cleared.
    expect(r2, isA<Failure<MobileAuthSession?>>());
    final cur = await st.readSession();
    expect(cur, isNotNull);
    expect(cur!.refreshToken, 'newer');

    // Secure storage recovers: the retained session is persisted.
    f.writeMode = 'ok';
    final again = await st.readSession();
    expect(again!.refreshToken, 'newer');
    expect(f.data.values.single, contains('newer'));
    // Cold start (new process object) restores the persisted session.
    expect((await _store(f).readSession())!.refreshToken, 'newer');
  });

  test('user stays authorised in-process: next sync rotates the NEW token',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final be = _Backend({'old': 'new', 'new': 'newer'});
    final repo = _repo(st, be);
    f.writeMode = 'hang';
    final r1 = await repo.syncSession(_sess('old'));
    expect(r1, isA<Failure<MobileAuthSession?>>());
    f.writeMode = 'ok'; // storage recovered
    final r2 = await repo.syncSession(_sess('old')); // stale object again
    expect(be.used, ['old', 'new']);
    expect(r2, isA<Success<MobileAuthSession?>>());
    expect((r2 as Success<MobileAuthSession?>).data!.refreshToken, 'newer');
    expect((await _store(f).readSession())!.refreshToken, 'newer');
  });

  test('logout during pending rotation: pending session is not restored',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final repo = _repo(st, _Backend({'old': 'new'}));
    f.writeMode = 'hang';
    await repo.syncSession(_sess('old')); // 'new' now pending in memory
    f.writeMode = 'ok';
    await repo.logout((await st.readSession())!);
    expect(await st.readSession(), isNull);
    expect(f.data, isEmpty);
    // A stale sync after logout must not call the server or revive anything.
    final be2 = _Backend({'old': 'new', 'new': 'x'});
    final r = await _repo(st, be2).syncSession(_sess('old'));
    expect(r, isA<Failure<MobileAuthSession?>>());
    expect(be2.refreshCalls, 0);
    expect(await st.readSession(), isNull);
  });

  test('logout while a refresh is in flight discards its result', () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final be = _Backend({'old': 'new'})
      ..refreshDelay = const Duration(milliseconds: 40);
    final repo = _repo(st, be);
    final sync = repo.syncSession(_sess('old'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await st.clearSession(); // logout while the request is in flight
    final r = await sync;
    expect(r, isA<Failure<MobileAuthSession?>>());
    expect(await st.readSession(), isNull);
    expect(f.data, isEmpty); // nothing resurrected on disk either
  });

  test(
      're-login as another account: stale refresh for the old one is discarded',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('oldA', user: 'A'));
    final be = _Backend({'oldA': 'newA'})
      ..refreshDelay = const Duration(milliseconds: 40);
    final repo = _repo(st, be);
    final sync = repo.syncSession(_sess('oldA', user: 'A'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await st.saveSession(_sess('B1', user: 'B')); // user B signs in
    final r = await sync;
    expect(r, isA<Failure<MobileAuthSession?>>());
    final cur = await st.readSession();
    expect(cur!.user!.id, 'B');
    expect(cur.refreshToken, 'B1');
    // A stale object of account A can never drive a sync for B's session.
    final be2 = _Backend({});
    final r2 = await _repo(st, be2).syncSession(_sess('oldA', user: 'A'));
    expect(r2, isA<Failure<MobileAuthSession?>>());
    expect(be2.refreshCalls, 0);
  });

  test('failed first login retains nothing and cannot authorise later',
      () async {
    final f = _Secure()..writeMode = 'hang';
    final st = _store(f);
    final r = await ApiMobileAuthRepository(
      apiClient: ApiClient(
          baseUrl: 'http://x/api',
          httpClient: MockClient((_) async => _j(200, _tokens('L1')))),
      sessionStorage: st,
    ).exchangeClerkSession(sessionToken: 't');
    expect(r, isA<Failure<MobileAuthSession>>());
    f.writeMode = 'ok';
    expect(await st.readSession(), isNull); // no hidden session
    expect(f.data, isEmpty); // not persisted later either
  });

  test('cold start after a successful save restores the rotated session',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final repo = _repo(st, _Backend({'old': 'new'}));
    final r = await repo.syncSession(_sess('old'));
    expect(r, isA<Success<MobileAuthSession?>>());
    expect((await _store(f).readSession())!.refreshToken, 'new');
  });

  test('final secure-storage failure: controlled errors, no Success, no wipe',
      () async {
    final f = _Secure()..writeMode = 'platform';
    final st = _store(f);
    st.saveSession(_sess('old')).ignore(); // initial state: nothing durable
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final be = _Backend({'old': 'new', 'new': 'newer'});
    final repo = _repo(st, be);
    // Seed an in-process session directly (as after a restore).
    final held = _sess('old');
    final r1 = await repo.syncSession(held);
    expect(r1, isA<Failure<MobileAuthSession?>>());
    final r2 = await repo.syncSession(held);
    expect(r2, isA<Failure<MobileAuthSession?>>());
    expect(be.used.where((t) => t == 'old').length, 1);
    expect((await st.readSession())!.refreshToken, 'newer'); // still in memory
    expect(f.data, isEmpty); // never written insecurely
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys()) {
      expect('${p.get(k)}', isNot(contains('newer')));
    }
  });

  test('concurrent refresh: one request, same result for every caller',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final be = _Backend({'old': 'new'})
      ..refreshDelay = const Duration(milliseconds: 30);
    final repo = _repo(st, be);
    final results = await Future.wait([
      repo.syncSession(_sess('old')),
      repo.syncSession(_sess('old')),
      repo.syncSession(_sess('old')),
    ]);
    expect(be.refreshCalls, 1);
    for (final r in results) {
      expect(r, isA<Success<MobileAuthSession?>>());
      expect((r as Success<MobileAuthSession?>).data!.refreshToken, 'new');
    }
    expect((await _store(f).readSession())!.refreshToken, 'new');
  });

  test('controller timeout: late rotation result is not lost or re-sent',
      () async {
    final f = _Secure();
    final st = _store(f);
    await st.saveSession(_sess('old'));
    final be = _Backend({'old': 'new', 'new': 'newer'})
      ..refreshDelay = const Duration(milliseconds: 60);
    final repo = _repo(st, be);
    final held = _sess('old');
    // The controller gives up after 10 ms (its syncTimeout) ...
    await expectLater(
        repo.syncSession(held).timeout(const Duration(milliseconds: 10)),
        throwsA(isA<TimeoutException>()));
    // ... and syncs again with the same held object while the first request
    // is still in flight: it joins it, no second 'old' is sent.
    final r = await repo.syncSession(held);
    expect(be.used.where((t) => t == 'old').length, 1);
    expect(r, isA<Success<MobileAuthSession?>>());
    expect((await _store(f).readSession())!.refreshToken, 'new');
  });
}
