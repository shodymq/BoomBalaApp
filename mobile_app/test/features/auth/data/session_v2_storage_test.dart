import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

const _key = 'mobile_auth_session_v2';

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

Map<String, dynamic> _legacyBlob({
  String? phone = '+77011234567',
  String? email,
  Map<String, dynamic>? user = const {
    'id': 'u-old',
    'phone': '+77011234567',
    'email': null,
  },
}) =>
    {
      'user': user,
      'phone': phone,
      'email': email,
      'accessToken': 'a',
      'refreshToken': 'r',
      'tokenType': 'bearer',
      'accessExpiresAt': null,
      'refreshExpiresAt': null,
      'verifiedAt': DateTime(2026, 1, 1).toIso8601String(),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  MobileAuthSession v2Unverified() => MobileAuthSession(
        user: const MobileAuthUser(id: 'u-v2'),
        accessToken: 'a2',
        refreshToken: 'r2',
        tokenType: 'bearer',
        verifiedAt: DateTime(2026, 2, 1),
        authState: const AuthState(
          phoneStatus: PhoneStatus.unverified,
          hasPassword: true,
          capabilities: AuthCapabilities({'verifyPhone': true}),
        ),
      );

  test('B8: a V2 unverified session (no phone, no email) survives a restart',
      () async {
    final secure = _Secure();
    await MobileAuthSessionStorage(secureStorage: secure)
        .saveSession(v2Unverified());

    // A new storage instance = a cold start reading the same keychain.
    final restored =
        await MobileAuthSessionStorage(secureStorage: secure).readSession();
    expect(restored, isNotNull);
    expect(restored!.user!.id, 'u-v2');
    expect(restored.phone, isNull);
    expect(restored.email, isNull);
    expect(restored.accountId, 'u-v2');
    expect(restored.authState!.phoneStatus, PhoneStatus.unverified);
    expect(restored.authState!.capabilities.values['verifyPhone'], isTrue);
  });

  test('old blob without authState (phone only) still reads', () async {
    final secure = _Secure()..data[_key] = jsonEncode(_legacyBlob());
    final s = await MobileAuthSessionStorage(secureStorage: secure)
        .readSession();
    expect(s, isNotNull);
    expect(s!.authState, isNull);
    expect(s.phone, '+77011234567');
    expect(s.user!.id, 'u-old');
  });

  test('old email-only blob without user still reads', () async {
    final secure = _Secure()
      ..data[_key] =
          jsonEncode(_legacyBlob(phone: null, email: 'a@b.kz', user: null));
    final s = await MobileAuthSessionStorage(secureStorage: secure)
        .readSession();
    expect(s, isNotNull);
    expect(s!.email, 'a@b.kz');
    expect(s.user, isNull);
  });

  test('a blob with no user id, phone or email is still rejected', () async {
    final secure = _Secure()
      ..data[_key] = jsonEncode(_legacyBlob(phone: null, user: null));
    expect(
        await MobileAuthSessionStorage(secureStorage: secure).readSession(),
        isNull);
    final noId = _Secure()
      ..data[_key] = jsonEncode(_legacyBlob(
          phone: null, user: {'id': '', 'phone': null, 'email': null}));
    expect(await MobileAuthSessionStorage(secureStorage: noId).readSession(),
        isNull);
  });

  test('a corrupt cached authState is ignored, the session survives',
      () async {
    final blob = _legacyBlob()..['authState'] = 'garbage';
    final secure = _Secure()..data[_key] = jsonEncode(blob);
    final s = await MobileAuthSessionStorage(secureStorage: secure)
        .readSession();
    expect(s, isNotNull);
    expect(s!.authState, isNull);
  });

  test('authState is overwritten by the next save (cache, not truth)',
      () async {
    final secure = _Secure();
    final storage = MobileAuthSessionStorage(secureStorage: secure);
    await storage.saveSession(v2Unverified());
    await storage.saveSession(v2Unverified().copyWith(
      authState: const AuthState(
        phoneStatus: PhoneStatus.verified,
        hasPassword: true,
      ),
      verifiedAt: DateTime(2026, 3, 1),
    ));
    final s = await MobileAuthSessionStorage(secureStorage: secure)
        .readSession();
    expect(s!.authState!.phoneStatus, PhoneStatus.verified);
  });

  test('copyWith keeps authState unless replaced or cleared', () {
    final base = v2Unverified();
    expect(base.copyWith(accessToken: 'x').authState, base.authState);
    expect(base.copyWith(clearAuthState: true).authState, isNull);
  });
}
