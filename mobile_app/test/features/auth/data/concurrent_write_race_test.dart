import 'dart:async';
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

/// Secure storage driven by explicit Completers: every write/delete waits for
/// the test to release it, and the whole call log is recorded.
class _Controlled implements FlutterSecureStorage {
  final data = <String, String>{};
  final log = <String>[];
  final pendingWrites = <(String value, Completer<void> gate)>[];
  bool gateWrites = true;
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    final key = a[#key] as String;
    if (i.memberName == #write) {
      final v = a[#value] as String;
      log.add('write:${_tag(v)}');
      if (!gateWrites) {
        data[key] = v;
        return Future<void>.value();
      }
      final gate = Completer<void>();
      pendingWrites.add((v, gate));
      return gate.future.then((_) => data[key] = v);
    }
    if (i.memberName == #read) {
      return Future<String?>.value(data[key]);
    }
    if (i.memberName == #delete) {
      log.add('delete:${data[key] == null ? "-" : _tag(data[key]!)}');
      data.remove(key);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }

  String _tag(String raw) => (jsonDecode(raw) as Map)['refreshToken'] as String;
}

MobileAuthSession _s(String refresh, {String user = 'A'}) => MobileAuthSession(
      user: MobileAuthUser(id: user, phone: '+7000'),
      phone: '+7000',
      accessToken: 'acc-$refresh',
      refreshToken: refresh,
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    );

MobileAuthSessionStorage _store(_Controlled f) => MobileAuthSessionStorage(
      secureStorage: f,
      allowMemoryFallback: false,
      platformTimeout: const Duration(seconds: 30), // never times out here
      retryDelays: const [],
    );

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('late completion of an older save never deletes the newer session',
      () async {
    final f = _Controlled();
    final st = _store(f);
    // 1. Save of session A starts; the Keychain write is held.
    final saveA =
        st.saveSession(_s('A1')).then((_) => 'ok', onError: (_) => 'discarded');
    await _pump();
    expect(f.pendingWrites.length, 1);
    // 2. New login B starts while A is in flight.
    final saveB = st
        .saveSession(_s('B1', user: 'B'))
        .then((_) => 'ok', onError: (_) => 'discarded');
    await _pump();
    // 3.-4. A's write completes late; then B's write is released and lands.
    f.gateWrites = false; // later writes go straight through
    // B's Keychain write lands FIRST if it was allowed to start concurrently...
    if (f.pendingWrites.length > 1) f.pendingWrites[1].$2.complete();
    await _pump();
    // ...and only then A's delayed write completes.
    f.pendingWrites.first.$2.complete();
    expect(await saveA, 'discarded'); // stale operation is undone
    expect(await saveB, 'ok'); // B confirmed
    // 5. B must be intact in secure storage and in memory.
    expect(f.data.values.single, contains('B1'));
    expect((await st.readSession())!.refreshToken, 'B1');
    expect((await _store(f).readSession())!.refreshToken, 'B1'); // cold start
    // No delete may have happened after B's write.
    final iB = f.log.indexOf('write:B1');
    expect(f.log.sublist(iB + 1).where((e) => e.startsWith('delete')), isEmpty,
        reason: 'log=${f.log}');
  });

  test('older REFRESH save (expectedEpoch) finishing late does not remove B',
      () async {
    final f = _Controlled()..gateWrites = false;
    final st = _store(f);
    await st.saveSession(_s('A0'));
    final epochA = st.epoch;
    f.gateWrites = true;
    final refreshSave = st
        .saveSession(_s('A1'), expectedEpoch: epochA, retainOnFailure: true)
        .then((_) => 'ok', onError: (_) => 'discarded');
    await _pump();
    f.gateWrites = false;
    final loginB = st.saveSession(_s('B1', user: 'B'));
    await _pump();
    if (f.pendingWrites.length > 1) f.pendingWrites[1].$2.complete();
    await _pump();
    f.pendingWrites.first.$2.complete(); // A's refresh write lands late
    expect(await refreshSave, 'discarded');
    await loginB;
    expect(f.data.values.single, contains('B1'));
    expect((await st.readSession())!.refreshToken, 'B1');
  });

  test('logout during a held write: the late write cannot resurrect it',
      () async {
    final f = _Controlled();
    final st = _store(f);
    final save =
        st.saveSession(_s('A1')).then((_) => 'ok', onError: (_) => 'discarded');
    await _pump();
    f.gateWrites = false;
    final out = st.clearSession();
    await _pump();
    f.pendingWrites.first.$2.complete();
    expect(await save, 'discarded');
    await out;
    expect(f.data, isEmpty);
    expect(await st.readSession(), isNull);
  });

  group('refreshSession()', () {
    http.Response jsonResp(int c, Object b) => http.Response(jsonEncode(b), c,
        headers: {'content-type': 'application/json'});
    ApiMobileAuthRepository makeRepo(
            MobileAuthSessionStorage s, List<String> sent) =>
        ApiMobileAuthRepository(
          apiClient: ApiClient(
              baseUrl: 'http://x/api',
              httpClient: MockClient((r) async {
                if (r.url.path.endsWith('/auth/refresh')) {
                  sent.add(
                      (jsonDecode(r.body) as Map)['refresh_token'] as String);
                  return jsonResp(200, {
                    'access_token': 'a',
                    'refresh_token': 'rot',
                    'token_type': 'bearer',
                    'expires_in_seconds': 900,
                    'refresh_expires_in_seconds': 86400,
                    'user': {'id': 'A', 'phone': '+7000'},
                  });
                }
                return http.Response('', 404);
              })),
          sessionStorage: s,
        );

    test(
        'after logout: no refresh token is sent, nothing is cleared or revived',
        () async {
      final f = _Controlled()..gateWrites = false;
      final st = _store(f);
      await st.saveSession(_s('A1'));
      await st.clearSession();
      final sent = <String>[];
      final r = await makeRepo(st, sent).refreshSession('A1');
      expect(r, isA<Failure<MobileAuthSession>>());
      expect(sent, isEmpty);
      expect(await st.readSession(), isNull);
    });

    test('after an account change: stale token is not sent and B survives',
        () async {
      final f = _Controlled()..gateWrites = false;
      final st = _store(f);
      await st.saveSession(_s('A1'));
      await st.saveSession(_s('B1', user: 'B')); // account B signs in
      final sent = <String>[];
      final r =
          await makeRepo(st, sent).refreshSession('A1'); // stale call for A
      expect(r, isA<Failure<MobileAuthSession>>());
      expect(sent, isEmpty); // neither A1 nor B1 sent
      final cur = await st.readSession();
      expect(cur!.refreshToken, 'B1');
      expect(f.data.values.single, contains('B1'));
    });

    test('a legitimately rotated-out token is mapped to the current one',
        () async {
      final f = _Controlled()..gateWrites = false;
      final st = _store(f);
      await st.saveSession(_s('A1'));
      final sent = <String>[];
      final repo = makeRepo(st, sent);
      final r1 = await repo.refreshSession('A1'); // A1 -> rot
      expect(r1, isA<Success<MobileAuthSession>>());
      final r2 = await repo.refreshSession('A1'); // stale caller, same account
      expect(sent.first, 'A1');
      expect(sent.length, 2);
      expect(sent[1], 'rot'); // current token, never the rotated-out A1
      expect(r2, isA<Success<MobileAuthSession>>());
    });
  });
}
