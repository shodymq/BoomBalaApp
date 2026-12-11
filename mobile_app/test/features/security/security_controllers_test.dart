import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';
import 'package:star_kids_mobile/features/security/presentation/controllers/otp_flow_controller.dart';
import 'package:star_kids_mobile/features/security/presentation/controllers/password_change_controller.dart';
import 'package:star_kids_mobile/features/security/presentation/controllers/password_reauth_controller.dart';
import 'package:star_kids_mobile/features/security/presentation/controllers/security_center_controller.dart';

import '../../helpers/fake_phone_password.dart';
import '../../helpers/fake_security.dart';

class _SyncRepo extends NoopAuthRepository {
  Result<MobileAuthSession?> answer = const Success<MobileAuthSession?>(null);
  void Function()? onSync;
  @override
  Future<Result<MobileAuthSession?>> syncSession(
      MobileAuthSession session) async {
    onSync?.call();
    return answer;
  }
}

void main() {
  group('PasswordReauthController', () {
    test('success returns a proof; empty password never leaves the device',
        () async {
      final repo = FakeAccountSecurityRepository();
      final c = PasswordReauthController(
          repository: repo, purpose: ReauthPurpose.accountDeletion);
      expect(await c.submit(''), isNull);
      expect(c.errorCode, 'validation_error');
      expect(repo.log, isEmpty);
      final proof = await c.submit('some password');
      expect(proof!.purpose, ReauthPurpose.accountDeletion);
      expect(repo.log, ['reauth:account_deletion']);
    });

    test('double tap sends one request', () async {
      final repo = FakeAccountSecurityRepository()..gate = Completer<void>();
      final c = PasswordReauthController(
          repository: repo, purpose: ReauthPurpose.sessionRevoke);
      final first = c.submit('pw');
      expect(await c.submit('pw'), isNull);
      repo.gate!.complete();
      expect(await first, isNotNull);
      expect(repo.log.length, 1);
    });

    test('wrong password is neutral; rate limit uses the server value',
        () async {
      var now = DateTime(2026, 5, 1, 12);
      final repo = FakeAccountSecurityRepository()
        ..failWith = const AccountSecurityException('rate_limited',
            retryAfterSeconds: 30);
      final c = PasswordReauthController(
          repository: repo, purpose: ReauthPurpose.phoneChange, now: () => now);
      expect(await c.submit('pw'), isNull);
      expect(c.errorCode, 'rate_limited');
      expect(c.blocked, isTrue);
      expect(c.secondsLeft, inInclusiveRange(30, 31));
      repo.log.clear();
      expect(await c.submit('pw'), isNull, reason: 'blocked until cooldown');
      expect(repo.log, isEmpty);
      now = now.add(const Duration(seconds: 31));
      expect(c.blocked, isFalse);
    });
  });

  group('OtpFlowController', () {
    OtpFlowController<String> make(FakePhoneOtpRepository repo,
        {DateTime Function()? now}) {
      return OtpFlowController<String>(
        now: now ?? () => repo.clock,
        request: () => repo.requestVerification(phone: '+7', locale: 'ru'),
        complete: (id, code) async {
          await repo.completeVerification(challengeId: id, code: code);
          return 'ok';
        },
      );
    }

    test('nothing is sent on construction (no SMS on input)', () {
      final repo = FakePhoneOtpRepository();
      make(repo);
      expect(repo.log, isEmpty);
    });

    test('request -> code -> done; cooldown is the server value', () async {
      final repo = FakePhoneOtpRepository();
      var now = repo.clock;
      final c = make(repo, now: () => now);
      expect(await c.requestCode(), isTrue);
      expect(c.status, OtpFlowStatus.awaitingCode);
      expect(c.secondsUntilResend, inInclusiveRange(60, 61));
      expect(await c.requestCode(), isFalse, reason: 'cooldown running');
      expect(repo.log.length, 1);
      now = now.add(const Duration(seconds: 61));
      expect(c.canRequest, isTrue);
      expect(await c.submitCode('123456'), isTrue);
      expect(c.status, OtpFlowStatus.done);
      expect(c.result, 'ok');
    });

    test('no server cooldown -> no invented cooldown', () async {
      final repo = FakePhoneOtpRepository()..resendAfter = null;
      final c = make(repo);
      await c.requestCode();
      expect(c.secondsUntilResend, 0);
    });

    test('only six ASCII digits ever reach the server', () async {
      final repo = FakePhoneOtpRepository();
      final c = make(repo);
      await c.requestCode();
      for (final bad in [
        '12345',
        '1234567',
        '12 456',
        '١٢٣٤٥٦',
        'abcdef',
        ''
      ]) {
        expect(await c.submitCode(bad), isFalse);
        expect(c.error!.code, 'validation_error');
      }
      expect(repo.log, ['verification-request']);
    });

    test(
        'a wrong code does NOT burn the challenge: user stays on the code step',
        () async {
      final repo = FakePhoneOtpRepository()
        ..failComplete = const AccountSecurityException('validation_error');
      final c = make(repo);
      await c.requestCode();
      expect(await c.submitCode('111111'), isFalse);
      expect(c.status, OtpFlowStatus.awaitingCode);
      repo.failComplete = null;
      expect(await c.submitCode('222222'), isTrue);
      expect(repo.log.where((l) => l.endsWith('request')).length, 1,
          reason: 'no new SMS for a retry of the code');
    });

    test('lost response is outcomeUnknown and is not retried', () async {
      final repo = FakePhoneOtpRepository()
        ..failComplete =
            const AccountSecurityException('network', outcomeUnknown: true);
      final c = make(repo);
      await c.requestCode();
      await c.submitCode('123456');
      expect(c.outcomeUnknown, isTrue);
      expect(
          repo.log.where((l) => l.startsWith('verification-complete')).length,
          1);
    });

    test('rate limited request blocks resend for the server seconds', () async {
      final repo = FakePhoneOtpRepository()
        ..failWith = const AccountSecurityException('rate_limited',
            retryAfterSeconds: 120);
      final c = make(repo);
      expect(await c.requestCode(), isFalse);
      expect(c.secondsUntilResend, inInclusiveRange(120, 121));
      expect(await c.requestCode(), isFalse);
      expect(repo.log.length, 1);
    });

    test('expired challenge: asks for a new code locally', () async {
      final repo = FakePhoneOtpRepository();
      var now = repo.clock;
      final c = make(repo, now: () => now);
      await c.requestCode();
      now = now.add(const Duration(minutes: 6));
      expect(await c.submitCode('123456'), isFalse);
      expect(c.error!.code, 'challenge_expired');
      expect(c.challengeExpired, isTrue);
    });

    test('double tap on submit sends one completion', () async {
      final repo = FakePhoneOtpRepository();
      final c = make(repo);
      await c.requestCode();
      repo.gate = Completer<void>();
      final first = c.submitCode('123456');
      expect(await c.submitCode('123456'), isFalse);
      repo.gate!.complete();
      await first;
      expect(
          repo.log.where((l) => l.startsWith('verification-complete')).length,
          1);
    });
  });

  group('SecurityCenterController', () {
    test('loads both sections; a failing sessions list keeps the rest',
        () async {
      final repo = FakeAccountSecurityRepository()
        ..sessionsFailure = const AccountSecurityException('network');
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async {});
      await c.load();
      expect(c.securityState, SecuritySection.ready);
      expect(c.sessionsState, SecuritySection.error);
      expect(c.snapshot!.hasPassword, isTrue);
    });

    test('current session first, newest next', () async {
      final repo = FakeAccountSecurityRepository()
        ..sessions = [
          DeviceSession(
              id: 'old', isCurrent: false, lastUsedAt: DateTime(2026, 1, 1)),
          DeviceSession(
              id: 'new', isCurrent: false, lastUsedAt: DateTime(2026, 3, 1)),
          const DeviceSession(id: 'cur', isCurrent: true),
        ];
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async {});
      await c.load();
      expect(c.sessions.map((s) => s.id), ['cur', 'new', 'old']);
    });

    test('revoking another session removes it; no logout', () async {
      var ended = 0;
      final repo = FakeAccountSecurityRepository();
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async => ended++);
      await c.load();
      await c.revokeSession(c.sessions.firstWhere((s) => !s.isCurrent));
      expect(c.sessions.map((s) => s.id), ['s-current']);
      expect(ended, 0);
    });

    test('revoking the CURRENT session ends the local session', () async {
      var ended = 0;
      final c = SecurityCenterController(
          repository: FakeAccountSecurityRepository(),
          endLocalSession: () async => ended++);
      await c.load();
      await c.revokeSession(c.sessions.firstWhere((s) => s.isCurrent));
      expect(ended, 1);
    });

    test('failed revoke keeps the list and reports a neutral code', () async {
      final repo = FakeAccountSecurityRepository();
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async {});
      await c.load();
      repo.failWith = const AccountSecurityException('network');
      expect(await c.revokeSession(c.sessions.last), isFalse);
      expect(c.sessions.length, 2);
      expect(c.actionError, 'network');
    });

    test('double tap on revoke sends one request', () async {
      final repo = FakeAccountSecurityRepository();
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async {});
      await c.load();
      repo.gate = Completer<void>();
      final first = c.revokeSession(c.sessions.last);
      expect(await c.revokeSession(c.sessions.last), isFalse);
      repo.gate!.complete();
      await first;
      expect(repo.log.where((l) => l.startsWith('revoke:')).length, 1);
    });

    test('revoke-others keeps only the current device', () async {
      final repo = FakeAccountSecurityRepository();
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async {});
      await c.load();
      expect(await c.revokeOthers(clerkSessionToken: 'clerk'), isTrue);
      expect(c.sessions.map((s) => s.id), ['s-current']);
      expect(c.lastRevokedCount, 1);
    });
  });

  group('PasswordChangeController', () {
    test('validates locally (12..128, no trim) then applies the bundle',
        () async {
      final repo = FakeAccountSecurityRepository();
      BundleResult? applied;
      final c = PasswordChangeController(
          repository: repo,
          policy: const PasswordPolicy(),
          onBundle: (r) => applied = r);
      final proof = ReauthProof(
          value: 'p',
          purpose: ReauthPurpose.passwordChange,
          expiresAt: DateTime(2030));
      expect(await c.submit(proof: proof, newPassword: 'short'), isFalse);
      expect(c.errorCode, 'validation_error');
      expect(repo.log, isEmpty);
      expect(
          await c.submit(
              proof: proof, newPassword: '            '), // 12 spaces
          isTrue,
          reason: 'spaces count, nothing is trimmed');
      expect(applied!.session, isNotNull);
      expect(c.done, isTrue);
    });
  });

  group('revoking a session that is already gone', () {
    test('session_not_found counts as done and refreshes', () async {
      final repo = FakeAccountSecurityRepository()
        ..failWith =
            const AccountSecurityException('session_not_found', statusCode: 404);
      final c = SecurityCenterController(
          repository: repo, endLocalSession: () async {});
      await c.load();
      repo.failWith = null;
      final other = c.sessions.firstWhere((s) => !s.isCurrent);
      repo.revokeFailure =
          const AccountSecurityException('session_not_found', statusCode: 404);
      expect(await c.revokeSession(other), isTrue);
      expect(c.actionError, isNull);
    });
  });

  group('password change lost response', () {
    test('outcomeUnknown triggers ONE reconcile and never repeats the change',
        () async {
      final repo = FakeAccountSecurityRepository()
        ..failWith =
            const AccountSecurityException('network', outcomeUnknown: true);
      var reconciles = 0;
      final c = PasswordChangeController(
          repository: repo,
          policy: const PasswordPolicy(),
          onBundle: (_) {},
          onOutcomeUnknown: () async => reconciles++);
      final proof = ReauthProof(
          value: 'p',
          purpose: ReauthPurpose.passwordChange,
          expiresAt: DateTime(2030));
      expect(await c.submit(proof: proof, newPassword: 'long enough pass1'),
          isFalse);
      expect(reconciles, 1);
      expect(repo.log.where((l) => l == 'change-password').length, 1);
    });

    test(
        'confirmed 401 after a lost answer -> Gateway "sign in with new password"',
        () async {
      final base = _SyncRepo();
      final c = MobileAuthController(
        repository: base,
        phonePasswordRepository: FakePhonePasswordRepository(),
        recoveryHandleStore: MemoryHandleStore(),
        phonePasswordAllowed: () => true,
      );
      await c.signInWithPhonePassword(
          phone: '+7 (701) 123-45-67', password: 'correct horse battery');
      base.onSync = () => c.onSessionRevoked(c.session!);
      await c.reconcileAfterPasswordChange();
      expect(c.status, MobileAuthStatus.unauthenticated);
      expect(c.sessionEndReason, SessionEndReason.passwordChanged);
    });

    test('offline reconcile keeps the session', () async {
      final base = _SyncRepo()
        ..answer = const Failure<MobileAuthSession?>('offline');
      final c = MobileAuthController(
        repository: base,
        phonePasswordRepository: FakePhonePasswordRepository(),
        recoveryHandleStore: MemoryHandleStore(),
        phonePasswordAllowed: () => true,
      );
      await c.signInWithPhonePassword(
          phone: '+7 (701) 123-45-67', password: 'correct horse battery');
      await c.reconcileAfterPasswordChange();
      expect(c.status, MobileAuthStatus.authenticated);
    });
  });

  group('MobileAuthController account key + bundle', () {
    test('rotateAccountKey stores the new key and returns it once', () async {
      final repo = FakePhonePasswordRepository()
        ..handleToReturn = 'NEWKEY0000000000000';
      final store = MemoryHandleStore();
      final c = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: repo,
        recoveryHandleStore: store,
        phonePasswordAllowed: () => true,
      );
      await c.signInWithPhonePassword(
          phone: '+7 (701) 123-45-67', password: 'correct horse battery');
      final proof = ReauthProof(
          value: 'p',
          purpose: ReauthPurpose.handleRotate,
          expiresAt: DateTime.now().add(const Duration(minutes: 5)));
      expect(await c.rotateAccountKey(proof), 'NEWKEY0000000000000');
      expect(store.data.values.single, 'NEWKEY0000000000000');
      // proof is spent: a second rotation with it never reaches the server
      expect(await c.rotateAccountKey(proof), isNull);
      expect(repo.log.where((l) => l == 'rotate').length, 1);
    });

    test('lost rotation answer: error is network, key not replaced', () async {
      final repo = FakePhonePasswordRepository();
      final store = MemoryHandleStore();
      final c = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: repo,
        recoveryHandleStore: store,
        phonePasswordAllowed: () => true,
      );
      await c.signInWithPhonePassword(
          phone: '+7 (701) 123-45-67', password: 'correct horse battery');
      repo.failWith = const PhonePasswordException('network');
      final proof = ReauthProof(
          value: 'p',
          purpose: ReauthPurpose.handleRotate,
          expiresAt: DateTime.now().add(const Duration(minutes: 5)));
      expect(await c.rotateAccountKey(proof), isNull);
      expect(c.keyRotationError!.code, 'network');
      expect(store.data, isEmpty);
    });

    test('applyBundleResult: reauthenticationRequired goes to the Gateway',
        () async {
      final c = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: FakePhonePasswordRepository(),
        recoveryHandleStore: MemoryHandleStore(),
        phonePasswordAllowed: () => true,
      );
      await c.signInWithPhonePassword(
          phone: '+7 (701) 123-45-67', password: 'correct horse battery');
      await c.applyBundleResult(const BundleResult.reauthenticationRequired());
      expect(c.status, MobileAuthStatus.unauthenticated);
      expect(c.sessionEndReason, SessionEndReason.reauthenticationRequired);
    });

    test('adoptSignedInSession (recovery / claim create) signs the user in',
        () async {
      final c = MobileAuthController(repository: NoopAuthRepository());
      c.adoptSignedInSession(v2Session(id: 'recovered'));
      expect(c.status, MobileAuthStatus.authenticated);
      expect(c.session!.user!.id, 'recovered');
    });
  });
}
