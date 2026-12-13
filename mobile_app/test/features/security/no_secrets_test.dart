import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/security/data/api_account_security_repository.dart';
import 'package:star_kids_mobile/features/security/data/api_phone_otp_repository.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';

import '../../helpers/auth_v2_fixtures.dart';

const _secrets = [
  'SuperSecretPassword!',
  'proof-secret-value',
  'AAAA-1111',
  'KEYSECRET00000000000',
  '+77011234567',
  'tok-access-secret',
  'tok-refresh-secret',
  '654321',
];

http.Response _json(int s, Object b) => http.Response(jsonEncode(b), s,
    headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('security layer prints/logs nothing and exceptions carry no secrets',
      () async {
    final lines = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => lines.add(m ?? '');
    final errors = <String>[];
    await runZoned(() async {
      final storage = MobileAuthSessionStorage();
      await storage.saveSession(MobileAuthSession(
        user: const MobileAuthUser(id: 'u1'),
        accessToken: 'tok-access-secret',
        refreshToken: 'tok-refresh-secret',
        tokenType: 'bearer',
        verifiedAt: DateTime(2026, 5, 1),
      ));
      var step = 0;
      final client = ApiClient(
        baseUrl: 'http://test.invalid/api/v1/mobile',
        httpClient: MockClient((r) async {
          step++;
          switch (step) {
            case 1:
              return _json(401, authV2Fixture('error_invalid_credentials_401'));
            case 2:
              return _json(200, {
                'reauthProof': 'proof-secret-value',
                'expiresInSeconds': 300
              });
            case 3:
              return _json(200, {
                'recoveryCodes': ['AAAA-1111'],
                'remainingCount': 1
              });
            case 4:
              return _json(200, {'recoveryHandle': 'KEYSECRET00000000000'});
            default:
              throw Exception('socket');
          }
        }),
      );
      final sec = ApiAccountSecurityRepository(
          apiClient: client, sessionStorage: storage);
      final otp =
          ApiPhoneOtpRepository(apiClient: client, sessionStorage: storage);
      final handle = ApiPhonePasswordRepository(
          apiClient: client, sessionStorage: storage);

      try {
        await sec.reauthWithPassword(
            password: 'SuperSecretPassword!',
            purpose: ReauthPurpose.phoneChange);
      } catch (e) {
        errors.add(e.toString());
      }
      final proof = await sec.reauthWithPassword(
          password: 'SuperSecretPassword!',
          purpose: ReauthPurpose.recoveryCodeEnroll);
      errors.add(proof.toString());
      final batch = await sec.completeRecoveryCodesRotation(
          challengeId: 'c', code: '654321', proof: proof);
      errors.add(batch.toString());
      final key = await handle.rotateRecoveryHandle(reauthProof: 'x');
      expect(key, 'KEYSECRET00000000000');
      for (final f in <Future<void> Function()>[
        () => otp.requestVerification(phone: '+77011234567', locale: 'ru'),
        () => sec.changePassword(
            proof: ReauthProof(
                value: 'proof-secret-value',
                purpose: ReauthPurpose.passwordChange,
                expiresAt: DateTime.now().add(const Duration(minutes: 5))),
            newPassword: 'SuperSecretPassword!'),
      ]) {
        try {
          await f();
        } catch (e) {
          errors.add(e.toString());
        }
      }
      errors.add(const RecoveryProof.recoveryCode('AAAA-1111').toString());
      errors.add(const PhonePasswordException('network').toString());
    },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => lines.add(line),
        ));
    debugPrint = originalDebugPrint;

    final blob = [...lines, ...errors].join('\n');
    for (final secret in _secrets) {
      expect(blob.contains(secret), isFalse, reason: 'leaked: $secret');
    }
  });

  test('no print/debugPrint of any kind in the Auth V2 sources', () {
    final dirs = [
      Directory('lib/features/security'),
      Directory('lib/features/auth/data'),
      Directory('lib/features/auth/presentation/phone_v2'),
    ];
    final offenders = <String>[];
    for (final dir in dirs) {
      for (final f in dir.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        final text = f.readAsStringSync();
        // Existing legacy storage may log token-free state words; V2 files may not.
        if (f.path.contains('mobile_auth_session_storage')) continue;
        if (RegExp(r'(^|[^A-Za-z_.])(print|debugPrint)\(').hasMatch(text)) {
          offenders.add(f.path);
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('flat reauth proof never appears in the exception for a bad purpose',
      () {
    final proof = ReauthProof(
        value: 'proof-secret-value',
        purpose: ReauthPurpose.phoneChange,
        expiresAt: DateTime.now().add(const Duration(minutes: 5)));
    try {
      proof.consume(ReauthPurpose.accountDeletion, DateTime.now());
    } on AccountSecurityException catch (e) {
      expect(e.toString().contains('proof-secret-value'), isFalse);
    }
  });
}
