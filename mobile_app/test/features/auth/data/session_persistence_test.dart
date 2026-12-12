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

/// Scriptable stand-in for the platform secure storage.
class _FakeSecure implements FlutterSecureStorage {
  final Map<String, String> data = {};
  // Behaviours consumed in order; empty queue = succeed.
  final List<String> writeScript = [];
  final List<String> readScript = [];
  final List<String> deleteScript = [];
  int writes = 0;
  bool landedDespiteTimeout = false;

  Never _fail(String kind) {
    switch (kind) {
      case 'missing':
        throw MissingPluginException('no plugin');
      case 'platform':
        throw PlatformException(code: 'keychain', message: 'denied');
      default:
        throw TimeoutException('slow');
    }
  }

  @override
  dynamic noSuchMethod(Invocation i) {
    final name = i.memberName;
    final args = i.namedArguments;
    final key = args[#key] as String;
    if (name == #write) {
      writes++;
      final b = writeScript.isEmpty ? 'ok' : writeScript.removeAt(0);
      if (b == 'ok') {
        data[key] = args[#value] as String;
        return Future<void>.value();
      }
      if (b == 'timeout-landed') {
        data[key] =
            args[#value] as String; // landed, but the call never returns
        return Completer<void>().future;
      }
      if (b == 'hang') return Completer<void>().future;
      _fail(b);
    }
    if (name == #read) {
      final b = readScript.isEmpty ? 'ok' : readScript.removeAt(0);
      if (b == 'ok') return Future<String?>.value(data[key]);
      if (b == 'hang') return Completer<String?>().future;
      if (b.startsWith('slow:')) {
        // Cold-start Keystore init: the value arrives, but late.
        final ms = int.parse(b.substring(5));
        return Future<String?>.delayed(
            Duration(milliseconds: ms), () => data[key]);
      }
      _fail(b);
    }
    if (name == #delete) {
      final b = deleteScript.isEmpty ? 'ok' : deleteScript.removeAt(0);
      if (b == 'ok') {
        data.remove(key);
        return Future<void>.value();
      }
      if (b == 'hang') return Completer<void>().future;
      _fail(b);
    }
    return super.noSuchMethod(i);
  }
}

MobileAuthSession _session(String refresh, {String access = 'a1'}) =>
    MobileAuthSession(
      user: const MobileAuthUser(id: 'u1', phone: '+77000000001'),
      phone: '+77000000001',
      accessToken: access,
      refreshToken: refresh,
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 11, 23),
    );

MobileAuthSessionStorage _storage(_FakeSecure f,
        {bool memoryFallback = false}) =>
    MobileAuthSessionStorage(
      secureStorage: f,
      allowMemoryFallback: memoryFallback,
      platformTimeout: const Duration(milliseconds: 20),
      retryDelays: const [Duration(milliseconds: 5), Duration(milliseconds: 5)],
    );

Map<String, dynamic> _tokenJson(String refresh) => {
      'access_token': 'acc-$refresh',
      'refresh_token': refresh,
      'token_type': 'bearer',
      'expires_in_seconds': 900,
      'refresh_expires_in_seconds': 86400,
      'user': {'id': 'u1', 'phone': '+77000000001'},
    };

ApiMobileAuthRepository _repo(
        MobileAuthSessionStorage s, MockClientHandler h) =>
    ApiMobileAuthRepository(
      apiClient: ApiClient(baseUrl: 'http://x/api', httpClient: MockClient(h)),
      sessionStorage: s,
    );

http.Response _json(int code, Object body) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('storage', () {
    // FL-P1-03: on Android the first read after a killed process took
    // 2.7-3.4 s (Keystore cipher init) and the 2 s bound turned a good stored
    // session into "signed out". Reads now have their own, longer bound.
    test('a slow cold-start read still restores the stored session', () async {
      final f = _FakeSecure();
      await _storage(f).saveSession(_session('r1'));
      f.readScript.add('slow:60'); // slower than the 20 ms write bound
      final s = MobileAuthSessionStorage(
        secureStorage: f,
        allowMemoryFallback: false,
        platformTimeout: const Duration(milliseconds: 20),
        readTimeout: const Duration(milliseconds: 500),
        retryDelays: const [Duration(milliseconds: 5)],
      );
      expect((await s.readSession())!.refreshToken, 'r1');
    });

    test('a read that never answers gives up (and never deletes)', () async {
      final f = _FakeSecure();
      await _storage(f).saveSession(_session('r1'));
      f.readScript.add('hang');
      final s = MobileAuthSessionStorage(
        secureStorage: f,
        allowMemoryFallback: false,
        platformTimeout: const Duration(milliseconds: 20),
        readTimeout: const Duration(milliseconds: 80),
        retryDelays: const [Duration(milliseconds: 5)],
      );
      expect(await s.readSession(), isNull);
      expect(f.data.values.single, contains('r1'));
    });

    test('secure write success is confirmed and restorable', () async {
      final f = _FakeSecure();
      final s = _storage(f);
      await s.saveSession(_session('r1'));
      expect(f.data.values.single, contains('r1'));
      expect((await _storage(f).readSession())!.refreshToken, 'r1');
    });

    test('write timeout that actually landed is confirmed by read-back',
        () async {
      final f = _FakeSecure()..writeScript.add('timeout-landed');
      final s = _storage(f);
      await s.saveSession(_session('r2')); // must not throw
      expect((await s.readSession())!.refreshToken, 'r2');
    });

    test('write timeout then bounded retry succeeds', () async {
      final f = _FakeSecure()..writeScript.addAll(['hang', 'ok']);
      final s = _storage(f);
      await s.saveSession(_session('r3'));
      expect(f.writes, 2);
      expect((await _storage(f).readSession())!.refreshToken, 'r3');
    });

    test('permanent timeout throws and never claims success', () async {
      final f = _FakeSecure()..writeScript.addAll(['hang', 'hang', 'hang']);
      final s = _storage(f);
      await expectLater(s.saveSession(_session('r4')),
          throwsA(isA<SessionPersistenceException>()));
      expect(f.writes, 3); // bounded: first attempt + 2 retries
      expect(f.data, isEmpty);
    });

    test('MissingPluginException is a failure outside flutter test', () async {
      final f = _FakeSecure()..writeScript.add('missing');
      final s = _storage(f);
      await expectLater(s.saveSession(_session('r5')),
          throwsA(isA<SessionPersistenceException>()));
    });

    test('PlatformException is a failure after bounded retries', () async {
      final f = _FakeSecure()
        ..writeScript.addAll(['platform', 'platform', 'platform']);
      final s = _storage(f);
      await expectLater(s.saveSession(_session('r6')),
          throwsA(isA<SessionPersistenceException>()));
      expect(f.writes, 3);
    });

    test('tokens are never written to SharedPreferences', () async {
      final f = _FakeSecure()
        ..writeScript.addAll(['platform', 'platform', 'platform']);
      final s = _storage(f);
      await expectLater(s.saveSession(_session('secret-refresh')),
          throwsA(isA<SessionPersistenceException>()));
      final p = await SharedPreferences.getInstance();
      for (final k in p.getKeys()) {
        expect('${p.get(k)}', isNot(contains('secret-refresh')));
      }
    });

    test('unpersisted rotated session stays usable and is re-persisted later',
        () async {
      final f = _FakeSecure()..writeScript.addAll(['hang', 'hang', 'hang']);
      final s = _storage(f);
      await expectLater(s.saveSession(_session('r7'), retainOnFailure: true),
          throwsA(isA<SessionPersistenceException>()));
      // Storage recovers: next read returns the fresh tokens AND persists them.
      final restored = await s.readSession();
      expect(restored!.refreshToken, 'r7');
      expect(f.data.values.single, contains('r7'));
      // Persisted now: a new process restores it.
      expect((await _storage(f).readSession())!.refreshToken, 'r7');
    });

    test('read failure or timeout never deletes the stored session', () async {
      final f = _FakeSecure();
      await _storage(f).saveSession(_session('r8'));
      final s = _storage(f);
      f.readScript.add('hang');
      expect(await s.readSession(), isNull);
      f.readScript.add('platform');
      expect(await s.readSession(), isNull);
      expect(f.data.values.single, contains('r8')); // still there
      expect((await s.readSession())!.refreshToken, 'r8');
    });

    test('logout with failing delete does not resurrect the session', () async {
      final f = _FakeSecure();
      final s = _storage(f);
      await s.saveSession(_session('r9'));
      f.deleteScript
          .addAll(List.filled(6, 'hang')); // 3 in clear, 3 in 1st read
      await s.clearSession(); // never throws
      expect(await s.readSession(), isNull); // in-process: signed out
      expect(f.data, isNotEmpty); // delete had failed...
      expect(await s.readSession(), isNull); // ...and the retry now succeeds
      expect(f.data, isEmpty);
    });
  });

  group('repository', () {
    test('login with a failed secure save returns Failure, not Success',
        () async {
      final f = _FakeSecure()..writeScript.addAll(['hang', 'hang', 'hang']);
      final repo =
          _repo(_storage(f), (_) async => _json(200, _tokenJson('rL')));
      final r = await repo.exchangeClerkSession(sessionToken: 't');
      expect(r, isA<Failure<MobileAuthSession>>());
      expect((r as Failure).message, isNot(contains('rL')));
    });

    test('login with a confirmed save returns Success', () async {
      final f = _FakeSecure();
      final repo =
          _repo(_storage(f), (_) async => _json(200, _tokenJson('rS')));
      final r = await repo.exchangeClerkSession(sessionToken: 't');
      expect(r, isA<Success<MobileAuthSession>>());
      expect(f.data.values.single, contains('rS'));
    });

    test('dev login with a failed save returns Failure', () async {
      final f = _FakeSecure()
        ..writeScript.addAll(['platform', 'platform', 'platform']);
      final repo =
          _repo(_storage(f), (_) async => _json(200, _tokenJson('rD')));
      final r = await repo.devLogin(
          phone: '+77000000001', verificationId: 'v', credential: 'c');
      expect(r, isA<Failure<MobileAuthSession>>());
    });

    test(
        'refresh rotation + failed save: Failure, rotated token kept, old token not reused',
        () async {
      final f = _FakeSecure();
      final storage = _storage(f);
      await storage.saveSession(_session('old'));
      var refreshCalls = 0;
      final repo = _repo(storage, (req) async {
        if (req.url.path.endsWith('/auth/refresh')) {
          refreshCalls++;
          return _json(200, _tokenJson('new'));
        }
        return _json(404, {});
      });
      f.writeScript.addAll(['hang', 'hang', 'hang']);
      final r = await repo.refreshSession('old');
      expect(r, isA<Failure<MobileAuthSession>>()); // no fictitious Success
      expect(refreshCalls, 1); // exactly one refresh, never retried with 'old'
      // The rotated session is retained for this process and persisted on
      // the next read; the OLD token is never what gets restored.
      final restored = await storage.readSession();
      expect(restored!.refreshToken, 'new');
      expect((await _storage(f).readSession())!.refreshToken, 'new');
    });

    test('restore after a successful refresh returns the rotated session',
        () async {
      final f = _FakeSecure();
      final storage = _storage(f);
      await storage.saveSession(_session('old'));
      final repo = _repo(storage, (_) async => _json(200, _tokenJson('new')));
      final r = await repo.refreshSession('old');
      expect(r, isA<Success<MobileAuthSession>>());
      expect((await _storage(f).readSession())!.refreshToken, 'new');
    });

    test(
        'soft sync with a failed save returns Failure and keeps the old stored session',
        () async {
      final f = _FakeSecure();
      final storage = _storage(f);
      final old = _session('keep');
      await storage.saveSession(old);
      final repo = _repo(
          storage,
          (_) async => _json(200, {
                'id': 'u1',
                'phone': '+77000000001',
                'email': 'new@example.com'
              }));
      f.writeScript.addAll(['hang', 'hang', 'hang']);
      final r = await repo.syncSession(old);
      expect(r, isA<Failure<MobileAuthSession?>>());
      expect(f.data.values.single, contains('keep'));
    });

    test('logout after a storage error still ends the session', () async {
      final f = _FakeSecure();
      final storage = _storage(f);
      await storage.saveSession(_session('rO'));
      final repo = _repo(storage, (_) async => http.Response('', 204));
      f.deleteScript.addAll(['platform', 'platform', 'platform']);
      final r = await repo.logout(_session('rO'));
      expect(r, isA<Success<void>>());
      expect(await storage.readSession(), isNull);
    });
  });
}
