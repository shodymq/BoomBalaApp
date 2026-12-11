import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/data/session_bundle.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

import '../../../helpers/auth_v2_fixtures.dart';

class _Secure implements FlutterSecureStorage {
  final Map<String, String> data = {};
  @override
  dynamic noSuchMethod(Invocation i) {
    final args = i.namedArguments;
    final key = args[#key] as String;
    switch (i.memberName) {
      case #write:
        data[key] = args[#value] as String;
        return Future<void>.value();
      case #read:
        return Future<String?>.value(data[key]);
      case #delete:
        data.remove(key);
        return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

MobileAuthSession _s(String id, String access, String refresh) =>
    MobileAuthSession(
      user: MobileAuthUser(id: id),
      accessToken: access,
      refreshToken: refresh,
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 2, 1),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final now = DateTime(2026, 3, 1);

  group('parseSessionBundle (golden fixtures)', () {
    test('flat form', () {
      final out =
          parseSessionBundle(authV2Fixture('login_200_verified'), now: now);
      expect(out!.session, isNotNull);
      expect(out.reauthenticationRequired, isFalse);
    });
    test('{session:…} envelope', () {
      final out = parseSessionBundle(
          authV2Fixture('login_200_envelope_session'),
          now: now);
      expect(out!.session, isNotNull);
    });
    test('reauthenticationRequired:true', () {
      final out = parseSessionBundle(
          authV2Fixture('completion_reauthentication_required'),
          now: now);
      expect(out!.reauthenticationRequired, isTrue);
      expect(out.session, isNull);
    });
    test('garbage and empty tokens are rejected', () {
      expect(parseSessionBundle(null, now: now), isNull);
      expect(parseSessionBundle({'x': 1}, now: now), isNull);
      expect(
          parseSessionBundle({
            'session': {
              'access_token': '',
              'refresh_token': '',
              'user': {'id': 'u'}
            }
          }, now: now),
          isNull);
    });
  });

  group('MobileAuthSessionStorage.applyBundle', () {
    test('applies atomically and bumps the epoch', () async {
      final secure = _Secure();
      final storage = MobileAuthSessionStorage(secureStorage: secure);
      await storage.saveSession(_s('u1', 'a1', 'r1'));
      final epoch = storage.epoch;
      await storage.applyBundle(_s('u1', 'a2', 'r2'), epochAtRequest: epoch);
      expect(storage.epoch, greaterThan(epoch));
      final stored = jsonDecode(secure.data['mobile_auth_session_v2']!);
      expect(stored['accessToken'], 'a2');
      expect((await storage.readSession())!.refreshToken, 'r2');
    });

    test('a late response of an older request never overwrites a newer bundle',
        () async {
      final storage = MobileAuthSessionStorage(secureStorage: _Secure());
      await storage.saveSession(_s('u1', 'a1', 'r1'));
      final epochOld = storage.epoch; // two requests started at the same epoch
      await storage.applyBundle(_s('u1', 'a-new', 'r-new'),
          epochAtRequest: epochOld);
      expect(
        () => storage.applyBundle(_s('u1', 'a-late', 'r-late'),
            epochAtRequest: epochOld),
        throwsA(isA<SessionSupersededException>()),
      );
      expect((await storage.readSession())!.accessToken, 'a-new');
    });

    test('an answer arriving after logout is dropped', () async {
      final storage = MobileAuthSessionStorage(secureStorage: _Secure());
      await storage.saveSession(_s('u1', 'a1', 'r1'));
      final epoch = storage.epoch;
      await storage.clearSession();
      await expectLater(
        storage.applyBundle(_s('u1', 'a2', 'r2'), epochAtRequest: epoch),
        throwsA(isA<SessionSupersededException>()),
      );
      expect(await storage.readSession(), isNull);
    });

    test('a bundle of ANOTHER account is refused', () async {
      final storage = MobileAuthSessionStorage(secureStorage: _Secure());
      await storage.saveSession(_s('u1', 'a1', 'r1'));
      await expectLater(
        storage.applyBundle(_s('u2', 'a2', 'r2'),
            epochAtRequest: storage.epoch),
        throwsA(isA<SessionSupersededException>()),
      );
      expect((await storage.readSession())!.user!.id, 'u1');
    });

    test('applySessionBundle with reauthenticationRequired writes nothing',
        () async {
      final storage = MobileAuthSessionStorage(secureStorage: _Secure());
      await storage.saveSession(_s('u1', 'a1', 'r1'));
      await applySessionBundle(
        storage,
        const SessionBundleOutcome.reauthenticationRequired(),
        epochAtRequest: storage.epoch,
      );
      expect((await storage.readSession())!.accessToken, 'a1');
    });
  });
}
