import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/security/data/api_account_security_repository.dart';
import 'package:star_kids_mobile/features/security/data/api_phone_otp_repository.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';

import '../../helpers/auth_v2_fixtures.dart';

http.Response _json(int status, Object body, {Map<String, String>? headers}) =>
    http.Response(jsonEncode(body), status,
        headers: {'content-type': 'application/json', ...?headers});

class _Rig {
  _Rig(this.answer) {
    storage = MobileAuthSessionStorage();
    final client = ApiClient(
      baseUrl: 'http://test.invalid/api/v1/mobile',
      httpClient: MockClient((request) async {
        requests.add(request);
        final f = failure;
        if (f != null) throw f;
        return answer(request);
      }),
    );
    security = ApiAccountSecurityRepository(
      apiClient: client,
      sessionStorage: storage,
      now: () => clock,
      onUnauthorized: () async => unauthorized++,
    );
    otp = ApiPhoneOtpRepository(
      apiClient: client,
      sessionStorage: storage,
      now: () => clock,
      clientPlatform: 'android',
      clientLabel: 'Pixel',
    );
  }

  final http.Response Function(http.Request) answer;
  final requests = <http.Request>[];
  Object? failure;
  int unauthorized = 0;
  DateTime clock = DateTime(2026, 5, 1, 12);
  late final MobileAuthSessionStorage storage;
  late final ApiAccountSecurityRepository security;
  late final ApiPhoneOtpRepository otp;

  Future<void> signIn({String id = 'fx-user-verified'}) =>
      storage.saveSession(MobileAuthSession(
        user: MobileAuthUser(id: id),
        accessToken: 'tok-access',
        refreshToken: 'tok-refresh',
        tokenType: 'bearer',
        verifiedAt: DateTime(2026, 5, 1),
      ));

  Map<String, dynamic> bodyOf(int i) =>
      jsonDecode(requests[i].body) as Map<String, dynamic>;
}

ReauthProof _pcProof(DateTime clock) =>
    _proof(ReauthPurpose.passwordChange, clock);

ReauthProof _proof(ReauthPurpose p, DateTime clock) => ReauthProof(
    value: 'proof-secret',
    purpose: p,
    expiresAt: clock.add(const Duration(minutes: 5)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ReauthProof', () {
    final now = DateTime(2026, 5, 1, 12);
    test('is one-time, purpose-bound, expiring, and never printed', () {
      final p = _proof(ReauthPurpose.sessionRevoke, now);
      expect(p.toString(), isNot(contains('proof-secret')));
      expect(() => p.consume(ReauthPurpose.accountDeletion, now),
          throwsA(isA<AccountSecurityException>()));
      expect(p.consume(ReauthPurpose.sessionRevoke, now), 'proof-secret');
      expect(p.isConsumed, isTrue);
      expect(() => p.consume(ReauthPurpose.sessionRevoke, now),
          throwsA(isA<AccountSecurityException>()));
    });
    test('an expired proof is refused', () {
      final p = _proof(ReauthPurpose.handleRotate, now);
      expect(
          () => p.consume(
              ReauthPurpose.handleRotate, now.add(const Duration(minutes: 6))),
          throwsA(isA<AccountSecurityException>()));
    });
    test('wire purposes match the contract', () {
      expect(ReauthPurpose.values.map((e) => e.wire), [
        'account_deletion',
        'phone_change',
        'identity_link',
        'recovery_code_enroll',
        'session_revoke',
        'handle_rotate',
        'password_change',
      ]);
    });
  });

  group('reauth', () {
    test('POST /auth/reauth/password sends password+purpose with bearer',
        () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('reauth_200')));
      await rig.signIn();
      final proof = await rig.security.reauthWithPassword(
          password: 'p w 12345678', purpose: ReauthPurpose.accountDeletion);
      expect(rig.requests.single.url.path, endsWith('/auth/reauth/password'));
      expect(rig.requests.single.headers['Authorization'], 'Bearer tok-access');
      expect(rig.bodyOf(0),
          {'password': 'p w 12345678', 'purpose': 'account_deletion'});
      expect(proof.purpose, ReauthPurpose.accountDeletion);
      expect(proof.expiresAt, rig.clock.add(const Duration(seconds: 300)));
      expect(proof.toString(), isNot(contains('fx-proof')));
    });

    test('wrong password is a neutral invalid_credentials, no session drop',
        () async {
      final rig = _Rig(
          (_) => _json(401, authV2Fixture('error_invalid_credentials_401')));
      await rig.signIn();
      await expectLater(
          rig.security.reauthWithPassword(
              password: 'x', purpose: ReauthPurpose.phoneChange),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'invalid_credentials')));
      expect(rig.unauthorized, 0,
          reason: 'a rejected password is not a dead session');
    });

    test('rate limit carries the server retryAfterSeconds', () async {
      final rig =
          _Rig((_) => _json(429, authV2Fixture('error_rate_limited_otp_429')));
      await rig.signIn();
      await expectLater(
          rig.security.reauthWithPassword(
              password: 'x', purpose: ReauthPurpose.phoneChange),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'rate_limited')
              .having((e) => e.retryAfterSeconds, 'retry', 45)));
    });

    test('signed out: no request is sent', () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('reauth_200')));
      await expectLater(
          rig.security.reauthWithPassword(
              password: 'x', purpose: ReauthPurpose.phoneChange),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'not_signed_in')));
      expect(rig.requests, isEmpty);
    });
  });

  group('security + sessions', () {
    test('GET /me/security parses methods, phone and recovery-code metadata',
        () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('security_200')));
      await rig.signIn();
      final s = await rig.security.loadSecurity();
      expect(s.hasPassword, isTrue);
      expect(s.signInMethods.identities.single.method, 'google');
      expect(s.signInMethods.phone, '+77011234567');
      expect(s.recoveryCodes!.remainingCount, 2);
      expect(s.recoveryCodes!.issuedAt, DateTime.utc(2026, 4, 1, 9, 30));
    });

    test('minimal /me/security (no methods, nullable date)', () async {
      final rig =
          _Rig((_) => _json(200, authV2Fixture('security_200_minimal')));
      await rig.signIn();
      final s = await rig.security.loadSecurity();
      expect(s.hasPassword, isFalse);
      expect(s.recoveryCodes!.issuedAt, isNull);
    });

    test('GET /me/sessions maps the allowed fields only', () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('sessions_200')));
      await rig.signIn();
      final list = await rig.security.listSessions();
      expect(list.length, 2);
      expect(list.first.isCurrent, isTrue);
      expect(list.first.platform, 'android');
      expect(list.first.label, 'Pixel 8');
      expect(list.last.platform, isNull);
      expect(
          await (() async {
            final rig2 =
                _Rig((_) => _json(200, authV2Fixture('sessions_200_empty')));
            await rig2.signIn();
            return rig2.security.listSessions();
          })(),
          isEmpty);
    });

    test('DELETE /me/sessions/{id} accepts 204 and encodes the id', () async {
      final rig = _Rig((_) => http.Response('', 204));
      await rig.signIn();
      await rig.security.revokeSession('a/b c');
      expect(rig.requests.single.method, 'DELETE');
      expect(rig.requests.single.url.path, endsWith('/me/sessions/a%2Fb%20c'));
    });

    test('revoke-others: password proof OR Clerk token, exactly one', () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('revoke_others_200')));
      await rig.signIn();
      expect(
          await rig.security.revokeOtherSessions(
              proof: _proof(ReauthPurpose.sessionRevoke, rig.clock)),
          3);
      expect(rig.bodyOf(0), {'reauthProof': 'proof-secret'});
      await rig.security.revokeOtherSessions(clerkSessionToken: 'clerk-fresh');
      expect(rig.bodyOf(1), {'clerkSessionToken': 'clerk-fresh'});
      await expectLater(rig.security.revokeOtherSessions(),
          throwsA(isA<AccountSecurityException>()));
      await expectLater(
          rig.security.revokeOtherSessions(
              proof: _proof(ReauthPurpose.sessionRevoke, rig.clock),
              clerkSessionToken: 'c'),
          throwsA(isA<AccountSecurityException>()));
      expect(rig.requests.length, 2);
    });

    test('a proof for another purpose never reaches the wire', () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('revoke_others_200')));
      await rig.signIn();
      await expectLater(
          rig.security.revokeOtherSessions(
              proof: _proof(ReauthPurpose.accountDeletion, rig.clock)),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'invalid_or_expired_proof')));
      expect(rig.requests, isEmpty);
    });

    test('plain 401 on an authed call triggers ONE reconcile hook', () async {
      final rig = _Rig((_) => _json(401, {
            'error': {'code': 'invalid_token'}
          }));
      await rig.signIn();
      await expectLater(rig.security.listSessions(),
          throwsA(isA<AccountSecurityException>()));
      expect(rig.unauthorized, 1);
      expect(rig.requests.length, 1, reason: 'no automatic retry');
    });
  });

  group('password change (contract 38a7d01)', () {
    test('applies the replacement bundle atomically', () async {
      final rig =
          _Rig((_) => _json(200, authV2Fixture('password_change_200_session')));
      await rig.signIn();
      final result = await rig.security.changePassword(
          proof: _pcProof(rig.clock), newPassword: 'new new new 22');
      expect(rig.bodyOf(0),
          {'reauthProof': 'proof-secret', 'newPassword': 'new new new 22'},
          reason: 'the current password is never sent again');
      expect(rig.requests.single.url.path,
          endsWith('/auth/phone/password/change'));
      expect(result.session!.accessToken, 'fx-access-2');
      expect((await rig.storage.readSession())!.refreshToken, 'fx-refresh-2');
    });

    test('reauthenticationRequired:true leaves the old pair untouched',
        () async {
      final rig = _Rig((_) =>
          _json(200, authV2Fixture('completion_reauthentication_required')));
      await rig.signIn();
      final result = await rig.security
          .changePassword(proof: _pcProof(rig.clock), newPassword: 'b');
      expect(result.reauthenticationRequired, isTrue);
      expect((await rig.storage.readSession())!.accessToken, 'tok-access');
    });

    test('a late answer after logout is dropped as operation_conflict',
        () async {
      late _Rig rig;
      rig = _Rig((_) {
        // The user logs out while the request is in flight.
        rig.storage.clearSession();
        return _json(200, authV2Fixture('password_change_200_session'));
      });
      await rig.signIn();
      final pending = rig.security
          .changePassword(proof: _pcProof(rig.clock), newPassword: 'b');
      await expectLater(
          pending,
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'operation_conflict')));
      expect(await rig.storage.readSession(), isNull);
    });

    test('lost response is outcomeUnknown and is NOT retried', () async {
      final rig = _Rig((_) => _json(200, {}));
      await rig.signIn();
      rig.failure = Exception('socket closed');
      await expectLater(
          rig.security
              .changePassword(proof: _pcProof(rig.clock), newPassword: 'b'),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.outcomeUnknown, 'unknown', isTrue)));
      expect(rig.requests.length, 1);
    });

    test('operation_conflict from the server is surfaced as is', () async {
      final rig = _Rig(
          (_) => _json(409, authV2Fixture('error_operation_conflict_409')));
      await rig.signIn();
      await expectLater(
          rig.security
              .changePassword(proof: _pcProof(rig.clock), newPassword: 'b'),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'operation_conflict')));
    });
  });

  group('phone change + recovery codes', () {
    test('phone change request consumes the proof, answers a challenge',
        () async {
      final rig = _Rig((_) => _json(202, authV2Fixture('challenge_202')));
      await rig.signIn();
      final c = await rig.security.requestPhoneChange(
          newPhone: '+77019876543',
          locale: 'ru',
          proof: _proof(ReauthPurpose.phoneChange, rig.clock));
      expect(rig.bodyOf(0), {
        'newPhone': '+77019876543',
        'locale': 'ru',
        'reauthProof': 'proof-secret'
      });
      expect(c.challengeId, 'ch-opaque-1');
      expect(c.resendAt, rig.clock.add(const Duration(seconds: 60)));
      expect(c.canResend(rig.clock), isFalse);
      expect(c.canResend(rig.clock.add(const Duration(seconds: 61))), isTrue);
    });

    test('server cooldown absent -> no invented cooldown', () async {
      final rig =
          _Rig((_) => _json(202, authV2Fixture('challenge_202_no_resend')));
      await rig.signIn();
      final c = await rig.security.requestPhoneChange(
          newPhone: '+77019876543',
          locale: 'kk',
          proof: _proof(ReauthPurpose.phoneChange, rig.clock));
      expect(c.resendAt, isNull);
      expect(c.canResend(rig.clock), isTrue);
    });

    test('phone change completion posts the additive reauthProof branch',
        () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('sign_in_methods_200')));
      await rig.signIn();
      final m = await rig.security.completePhoneChange(
          phone: '+77019876543',
          challengeId: 'ch-1',
          code: '123456',
          proof: _proof(ReauthPurpose.phoneChange, rig.clock));
      expect(rig.requests.single.url.path,
          endsWith('/me/sign-in-methods/phone/change'));
      expect(rig.bodyOf(0)['reauthProof'], 'proof-secret');
      expect(rig.bodyOf(0).containsKey('clerkSessionToken'), isFalse);
      expect(m.phone, '+77019876543');
    });

    test('rotation: request then complete returns codes once, wire is exact',
        () async {
      final rig = _Rig((r) => r.url.path.endsWith('/request')
          ? _json(202, authV2Fixture('challenge_202'))
          : _json(200, authV2Fixture('recovery_codes_200')));
      await rig.signIn();
      final c = await rig.security.requestRecoveryCodesRotation(
          locale: 'ru',
          proof: _proof(ReauthPurpose.recoveryCodeEnroll, rig.clock));
      expect(rig.bodyOf(0),
          {'locale': 'ru', 'passwordReauthProof': 'proof-secret'});
      final batch = await rig.security.completeRecoveryCodesRotation(
          challengeId: c.challengeId,
          code: '123456',
          proof: _proof(ReauthPurpose.recoveryCodeEnroll, rig.clock));
      expect(rig.bodyOf(1)['challengeId'], 'ch-opaque-1');
      expect(batch.codes.length, 3);
      expect(batch.remainingCount, 3);
      expect(batch.toString(), isNot(contains('AAAA')));
    });

    test('a rotation answer without codes is bad_response (nothing shown)',
        () async {
      final rig =
          _Rig((_) => _json(200, {'recoveryCodes': [], 'remainingCount': 0}));
      await rig.signIn();
      await expectLater(
          rig.security.completeRecoveryCodesRotation(
              challengeId: 'c',
              code: '123456',
              proof: _proof(ReauthPurpose.recoveryCodeEnroll, rig.clock)),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'bad_response')));
    });
  });

  group('phone OTP flows', () {
    test('verification request/complete; authState is cached, tokens untouched',
        () async {
      final rig = _Rig((r) => r.url.path.endsWith('/request')
          ? _json(202, authV2Fixture('challenge_202'))
          : _json(200, authV2Fixture('verification_complete_200')));
      await rig.signIn();
      final c = await rig.otp
          .requestVerification(phone: '+77011234567', locale: 'ru');
      expect(rig.bodyOf(0), {'phone': '+77011234567', 'locale': 'ru'});
      final state = await rig.otp
          .completeVerification(challengeId: c.challengeId, code: '654321');
      expect(rig.bodyOf(1), {'challengeId': 'ch-opaque-1', 'code': '654321'});
      expect(state.capabilities.values['changePhone'], isTrue);
      final stored = (await rig.storage.readSession())!;
      expect(stored.accessToken, 'tok-access');
      expect(stored.authState!.phoneStatus.name, 'verified');
    });

    test(
        'phone_claim_required opens the explicit claim scenario, no data moved',
        () async {
      final rig = _Rig(
          (_) => _json(409, authV2Fixture('error_phone_claim_required_409')));
      await rig.signIn();
      await expectLater(
          rig.otp.completeVerification(challengeId: 'c', code: '123456'),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'phone_claim_required')));
      expect((await rig.storage.readSession())!.authState, isNull);
    });

    test('recovery request is public (no bearer) and neutral', () async {
      final rig = _Rig((_) => _json(202, authV2Fixture('challenge_202')));
      await rig.signIn();
      await rig.otp.requestRecovery(phone: '+77011234567', locale: 'kk');
      expect(rig.requests.single.headers.containsKey('Authorization'), isFalse);
    });

    test('recovery completion: new sign-in, client headers, proof shape',
        () async {
      final rig = _Rig((_) => _json(200, authV2Fixture('login_200_verified')));
      final s = await rig.otp.completeRecovery(
        challengeId: 'ch',
        code: '123456',
        newPassword: 'brand new pass 1',
        recoveryProof: const RecoveryProof.recoveryCode('RC-1'),
      );
      expect(rig.bodyOf(0)['recoveryProof'],
          {'kind': 'recovery_code', 'code': 'RC-1'});
      expect(rig.requests.single.headers['X-Client-Platform'], 'android');
      expect(rig.requests.single.headers['X-Client-Label'], 'Pixel');
      expect(s.accessToken, 'fx-access-1');
      expect((await rig.storage.readSession())!.accessToken, 'fx-access-1');
    });

    test('Clerk recovery proof shape', () {
      expect(const RecoveryProof.clerk('t').toJson(),
          {'kind': 'clerk', 'sessionToken': 't'});
    });

    test('claim create: public, 201 session', () async {
      final rig = _Rig((_) => _json(201, authV2Fixture('login_200_verified')));
      await rig.otp.completeClaimCreate(
          challengeId: 'c',
          code: '123456',
          newPassword: 'brand new pass 1',
          consentVersion: 'v1');
      expect(rig.bodyOf(0)['mode'], 'create');
      expect(rig.requests.single.headers.containsKey('Authorization'), isFalse);
    });

    test('claim attach: bearer + fresh proof, returns authState', () async {
      final rig =
          _Rig((_) => _json(200, authV2Fixture('verification_complete_200')));
      await rig.signIn();
      await rig.otp.completeClaimAttach(
          challengeId: 'c',
          code: '123456',
          proof: _proof(ReauthPurpose.phoneChange, rig.clock));
      expect(rig.bodyOf(0)['mode'], 'attach');
      expect(rig.requests.single.headers['Authorization'], 'Bearer tok-access');
    });

    test('feature_unavailable (404) and capability errors keep their codes',
        () async {
      final rig = _Rig(
          (_) => _json(404, authV2Fixture('error_feature_unavailable_404')));
      await rig.signIn();
      await expectLater(
          rig.otp.requestVerification(phone: '+77011234567', locale: 'ru'),
          throwsA(isA<AccountSecurityException>()
              .having((e) => e.code, 'code', 'feature_unavailable')));
    });
  });

  group('no secrets in errors', () {
    test('exception strings never contain input values', () async {
      final rig = _Rig(
          (_) => _json(401, authV2Fixture('error_invalid_credentials_401')));
      await rig.signIn();
      try {
        await rig.security.reauthWithPassword(
            password: 'SuperSecretPassword!',
            purpose: ReauthPurpose.phoneChange);
        fail('should throw');
      } on AccountSecurityException catch (e) {
        expect(e.toString(), isNot(contains('SuperSecret')));
        expect(e.toString(), isNot(contains('tok-access')));
      }
    });
  });
}
