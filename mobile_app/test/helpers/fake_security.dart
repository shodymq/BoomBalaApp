import 'dart:async';

import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/sign_in_methods.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';

import 'fake_phone_password.dart';

/// Test-only fakes for the Auth V2 security layer. Nothing here is reachable
/// from lib/.
class FakeAccountSecurityRepository implements AccountSecurityRepository {
  final log = <String>[];
  AccountSecurityException? failWith;
  Completer<void>? gate;
  DateTime clock = DateTime(2026, 5, 1, 12);

  AccountSecuritySnapshot snapshot = const AccountSecuritySnapshot(
    hasPassword: true,
    signInMethods: SignInMethods(identities: []),
    recoveryCodes: RecoveryCodesInfo(remainingCount: 2),
  );
  List<DeviceSession> sessions = const [
    DeviceSession(
        id: 's-current',
        isCurrent: true,
        platform: 'android',
        label: 'Pixel 8'),
    DeviceSession(id: 's-other', isCurrent: false, platform: 'ios'),
  ];
  Object? sessionsFailure;
  Object? failLoadSecurity;

  Future<void> _enter(String what) async {
    log.add(what);
    if (gate != null) await gate!.future;
    if (failWith != null) throw failWith!;
  }

  @override
  Future<ReauthProof> reauthWithPassword({
    required String password,
    required ReauthPurpose purpose,
  }) async {
    await _enter('reauth:${purpose.wire}');
    return ReauthProof(
      value: 'proof-${purpose.wire}',
      purpose: purpose,
      expiresAt: clock.add(const Duration(minutes: 5)),
    );
  }

  @override
  Future<AccountSecuritySnapshot> loadSecurity() async {
    await _enter('security');
    final f = failLoadSecurity;
    if (f != null) throw f;
    return snapshot;
  }

  @override
  Future<List<DeviceSession>> listSessions() async {
    log.add('sessions');
    final f = sessionsFailure;
    if (f != null) throw f;
    return sessions;
  }

  @override
  Future<void> revokeSession(String id) async {
    await _enter('revoke:$id');
    final f = revokeFailure;
    if (f != null) throw f;
  }

  AccountSecurityException? revokeFailure;

  @override
  Future<int> revokeOtherSessions(
      {ReauthProof? proof, String? clerkSessionToken}) async {
    await _enter('revoke-others:${proof != null ? 'proof' : 'clerk'}');
    return 1;
  }

  @override
  Future<BundleResult> changePassword({
    required ReauthProof proof,
    required String newPassword,
  }) async {
    await _enter('change-password');
    return BundleResult.replaced(v2Session());
  }

  @override
  Future<V2OtpChallenge> requestPhoneChange({
    required String newPhone,
    required String locale,
    required ReauthProof proof,
  }) async {
    await _enter('phone-change-request');
    return _challenge();
  }

  @override
  Future<SignInMethods> completePhoneChange({
    required String phone,
    required String challengeId,
    required String code,
    required ReauthProof proof,
  }) async {
    await _enter('phone-change-complete');
    return const SignInMethods(identities: []);
  }

  @override
  Future<V2OtpChallenge> requestRecoveryCodesRotation({
    required String locale,
    required ReauthProof proof,
  }) async {
    await _enter('codes-request');
    return _challenge();
  }

  @override
  Future<RecoveryCodesBatch> completeRecoveryCodesRotation({
    required String challengeId,
    required String code,
    required ReauthProof proof,
  }) async {
    await _enter('codes-complete');
    return const RecoveryCodesBatch(
        codes: ['AAAA-1111', 'BBBB-2222'], remainingCount: 2);
  }

  V2OtpChallenge _challenge() => V2OtpChallenge(
        challengeId: 'ch-1',
        expiresAt: clock.add(const Duration(minutes: 5)),
        resendAt: clock.add(const Duration(seconds: 60)),
      );
}

class FakePhoneOtpRepository implements PhoneOtpRepository {
  final log = <String>[];
  AccountSecurityException? failWith;
  AccountSecurityException? failComplete;
  Completer<void>? gate;
  DateTime clock = DateTime(2026, 5, 1, 12);
  Duration? resendAfter = const Duration(seconds: 60);

  V2OtpChallenge challenge() => V2OtpChallenge(
        challengeId: 'ch-1',
        expiresAt: clock.add(const Duration(minutes: 5)),
        resendAt: resendAfter == null ? null : clock.add(resendAfter!),
      );

  Future<void> _enter(String what, {bool complete = false}) async {
    log.add(what);
    if (gate != null) await gate!.future;
    if (complete && failComplete != null) throw failComplete!;
    if (failWith != null) throw failWith!;
  }

  @override
  Future<V2OtpChallenge> requestVerification(
      {required String phone, required String locale}) async {
    await _enter('verification-request');
    return challenge();
  }

  @override
  Future<AuthState> completeVerification(
      {required String challengeId, required String code}) async {
    await _enter('verification-complete:$code', complete: true);
    return const AuthState(
        phoneStatus: PhoneStatus.verified, hasPassword: true);
  }

  @override
  Future<V2OtpChallenge> requestClaim(
      {required String phone, required String locale}) async {
    await _enter('claim-request');
    return challenge();
  }

  @override
  Future<AuthState> completeClaimAttach(
      {required String challengeId,
      required String code,
      required ReauthProof proof}) async {
    await _enter('claim-attach', complete: true);
    return const AuthState(
        phoneStatus: PhoneStatus.verified, hasPassword: true);
  }

  @override
  Future<MobileAuthSession> completeClaimCreate(
      {required String challengeId,
      required String code,
      required String newPassword,
      required String consentVersion}) async {
    await _enter('claim-create', complete: true);
    return v2Session(id: 'claim-new');
  }

  @override
  Future<V2OtpChallenge> requestRecovery(
      {required String phone, required String locale}) async {
    await _enter('recovery-request');
    return challenge();
  }

  @override
  Future<MobileAuthSession> completeRecovery(
      {required String challengeId,
      required String code,
      required String newPassword,
      required RecoveryProof recoveryProof}) async {
    await _enter('recovery-complete', complete: true);
    return v2Session(id: 'recovered');
  }
}
