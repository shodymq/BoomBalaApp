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

/// A native Keychain that cannot be cancelled: the first N writes are
/// "abandoned" (their Dart future times out) but still LAND later, when the
/// test releases them, possibly after newer writes.
class _Native implements FlutterSecureStorage {
  final data = <String, String>{};
  final heldWrites = <(String value, Completer<void> release)>[];
  int holdNext = 0; // how many upcoming writes to hold
  String deleteMode = 'ok'; // ok | platform | hang
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    final key = a[#key] as String;
    if (i.memberName == #write) {
      final v = a[#value] as String;
      if (holdNext > 0) {
        holdNext--;
        final c = Completer<void>();
        heldWrites.add((v, c));
        return c.future.then((_) => data[key] = v); // lands late
      }
      data[key] = v;
      return Future<void>.value();
    }
    if (i.memberName == #read) return Future<String?>.value(data[key]);
    if (i.memberName == #delete) {
      if (deleteMode == 'platform') throw PlatformException(code: 'keychain');
      if (deleteMode == 'hang') return Completer<void>().future;
      data.remove(key);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

String _tag(String raw) => (jsonDecode(raw) as Map)['refreshToken'] as String;

MobileAuthSession _s(String r, {String user = 'A'}) => MobileAuthSession(
      user: MobileAuthUser(id: user, phone: '+7000'),
      phone: '+7000',
      accessToken: 'acc-$r',
      refreshToken: r,
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    );

MobileAuthSessionStorage _store(_Native f) => MobileAuthSessionStorage(
      secureStorage: f,
      allowMemoryFallback: false,
      platformTimeout: const Duration(milliseconds: 20),
      retryDelays: const [],
    );

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 60));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('A abandoned by timeout, B saved, A lands late: B is restored',
      () async {
    final f = _Native()..holdNext = 1;
    final st = _store(f);
    await expectLater(st.saveSession(_s('A1')),
        throwsA(isA<SessionPersistenceException>())); // Dart gave up on A
    await st.saveSession(_s('B1', user: 'B')); // B lands normally
    expect(_tag(f.data.values.single), 'B1');
    f.heldWrites.single.$2.complete(); // native A finally lands over B
    await _settle();
    expect(_tag(f.data.values.single), 'B1',
        reason: 'B destroyed or A restored');
    expect((await st.readSession())!.refreshToken, 'B1');
    expect((await _store(f).readSession())!.refreshToken, 'B1'); // cold start
  });

  test('failed login A lands late with no B: it must not authorise later',
      () async {
    final f = _Native()..holdNext = 1;
    final st = _store(f);
    await expectLater(
        st.saveSession(_s('A1')), throwsA(isA<SessionPersistenceException>()));
    expect(f.data, isEmpty);
    f.heldWrites.single.$2.complete();
    await _settle();
    expect(f.data, isEmpty, reason: 'orphan login session survived');
    expect(await _store(f).readSession(), isNull); // cold start
  });

  test('A abandoned, user logs out, A lands late: not restored', () async {
    final f = _Native()..holdNext = 1;
    final st = _store(f);
    await expectLater(st.saveSession(_s('A1'), retainOnFailure: true),
        throwsA(isA<SessionPersistenceException>()));
    await st.clearSession();
    f.heldWrites.single.$2.complete();
    await _settle();
    expect(f.data, isEmpty);
    expect(await _store(f).readSession(), isNull);
  });

  test(
      'A lands late after B; the repair delete also fails: stays signed-out '
      'in-process and keeps retrying', () async {
    final f = _Native()..holdNext = 1;
    final st = _store(f);
    await expectLater(
        st.saveSession(_s('A1')), throwsA(isA<SessionPersistenceException>()));
    await st.clearSession(); // signed out; nothing authoritative
    f.deleteMode = 'platform'; // Keychain refuses deletes
    f.heldWrites.single.$2.complete(); // A lands
    await _settle();
    expect(f.data.isNotEmpty, isTrue); // cannot be removed natively
    expect(await st.readSession(), isNull); // but this process never uses it
    f.deleteMode = 'ok'; // Keychain recovers
    expect(await st.readSession(), isNull);
    expect(f.data, isEmpty); // retried and removed
  });

  group('cross-account refreshSession()', () {
    http.Response jr(int c, Object b) => http.Response(jsonEncode(b), c,
        headers: {'content-type': 'application/json'});
    ApiMobileAuthRepository repo(MobileAuthSessionStorage s, List<String> sent,
            {Duration delay = Duration.zero}) =>
        ApiMobileAuthRepository(
          apiClient: ApiClient(
              baseUrl: 'http://x/api',
              httpClient: MockClient((r) async {
                if (r.url.path.endsWith('/auth/refresh')) {
                  final t =
                      (jsonDecode(r.body) as Map)['refresh_token'] as String;
                  sent.add(t);
                  if (delay > Duration.zero) await Future<void>.delayed(delay);
                  return jr(200, {
                    'access_token': 'a',
                    'refresh_token': '$t-rot',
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
        'A rotates, B logs in WITHOUT clearSession: stale A token sends nothing',
        () async {
      final f = _Native();
      final st = _store(f);
      await st.saveSession(_s('A1'));
      final sent = <String>[];
      final r = repo(st, sent);
      expect(await r.refreshSession('A1'), isA<Success<MobileAuthSession>>());
      expect(sent, ['A1']);
      await st.saveSession(_s('B1', user: 'B')); // new account, no clear
      final stale = await r.refreshSession('A1'); // stale call for A
      expect(stale, isA<Failure<MobileAuthSession>>());
      expect(sent, ['A1'], reason: 'B refresh token must never be sent for A');
      expect((await st.readSession())!.refreshToken, 'B1');
      expect(_tag(f.data.values.single), 'B1');
    });

    test('account changes during an unfinished refreshSession()', () async {
      final f = _Native();
      final st = _store(f);
      await st.saveSession(_s('A1'));
      final sent = <String>[];
      final r = repo(st, sent, delay: const Duration(milliseconds: 40));
      final inFlight = r.refreshSession('A1');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await st.saveSession(_s('B1', user: 'B')); // B signs in meanwhile
      final res = await inFlight;
      expect(res, isA<Failure<MobileAuthSession>>()); // A's result discarded
      expect((await st.readSession())!.refreshToken, 'B1');
      expect(_tag(f.data.values.single), 'B1');
      // A stale follow-up still sends nothing.
      sent.clear();
      expect(await r.refreshSession('A1'), isA<Failure<MobileAuthSession>>());
      expect(sent, isEmpty);
    });
  });
}
