import '../../auth/domain/auth_state.dart';
import '../../auth/domain/mobile_auth_session.dart';
import '../../auth/domain/sign_in_methods.dart';

/// What a one-time password re-authentication proof is good for. Wire values
/// are the contract's `purpose` strings (§3, B7, §8).
enum ReauthPurpose {
  accountDeletion('account_deletion'),
  phoneChange('phone_change'),
  identityLink('identity_link'),
  recoveryCodeEnroll('recovery_code_enroll'),
  sessionRevoke('session_revoke'),
  handleRotate('handle_rotate'),
  passwordChange('password_change');

  const ReauthPurpose(this.wire);
  final String wire;
}

/// A one-time, purpose-bound proof that the user just typed their password.
///
/// * NEVER persisted, never logged, never put in a route or state restoration:
///   it lives in memory for the duration of one operation.
/// * [consume] hands the value out exactly once; a second call fails.
class ReauthProof {
  ReauthProof({
    required String value,
    required this.purpose,
    required this.expiresAt,
  }) : _value = value;

  final ReauthPurpose purpose;
  final DateTime expiresAt;
  String? _value;

  bool get isConsumed => _value == null;

  bool isUsable(DateTime now) => !isConsumed && now.isBefore(expiresAt);

  /// Same checks as [consume] but the proof stays usable. For flows where the
  /// server verifies the proof at the OTP request and spends it at completion
  /// (§3 phone change / recovery-code rotation): the request peeks, the
  /// completion consumes.
  String peek(ReauthPurpose expected, DateTime now) {
    final value = _value;
    if (value == null || purpose != expected || !now.isBefore(expiresAt)) {
      throw const AccountSecurityException('invalid_or_expired_proof');
    }
    return value;
  }

  /// Returns the opaque value once. Throws when it was already used, expired,
  /// or is meant for another operation.
  String consume(ReauthPurpose expected, DateTime now) {
    final value = _value;
    if (value == null || purpose != expected || !now.isBefore(expiresAt)) {
      throw const AccountSecurityException('invalid_or_expired_proof');
    }
    _value = null;
    return value;
  }

  @override
  String toString() => 'ReauthProof(${purpose.wire}, <redacted>)';
}

/// Safe, secret-free failure of a V2 security operation. [code] is the
/// contract `error.code` or one of: `network`, `bad_response`,
/// `not_signed_in`, `session_storage`, `unauthorized`.
class AccountSecurityException implements Exception {
  const AccountSecurityException(
    this.code, {
    this.retryAfterSeconds,
    this.statusCode,
    this.outcomeUnknown = false,
  });

  final String code;
  final int? retryAfterSeconds;
  final int? statusCode;

  /// The request may have reached the server (timeout / lost response). A
  /// mutation is NEVER retried automatically in that case.
  final bool outcomeUnknown;

  @override
  String toString() => 'AccountSecurityException($code)';
}

class RecoveryCodesInfo {
  const RecoveryCodesInfo({required this.remainingCount, this.issuedAt});
  final int remainingCount;
  final DateTime? issuedAt;
}

class AccountSecuritySnapshot {
  const AccountSecuritySnapshot({
    required this.hasPassword,
    required this.signInMethods,
    this.recoveryCodes,
  });

  final bool hasPassword;
  final SignInMethods signInMethods;
  final RecoveryCodesInfo? recoveryCodes;
}

/// One of the user's own active sessions. No IP, no raw device id, no token
/// material: only what the person recognises.
class DeviceSession {
  const DeviceSession({
    required this.id,
    required this.isCurrent,
    this.platform,
    this.label,
    this.createdAt,
    this.lastUsedAt,
    this.expiresAt,
  });

  final String id;
  final bool isCurrent;
  final String? platform;
  final String? label;
  final DateTime? createdAt;
  final DateTime? lastUsedAt;
  final DateTime? expiresAt;
}

/// An OTP challenge the server opened (`202 {challengeId, expiresInSeconds}`).
/// [resendAfterSeconds] comes from the server's own limits; the client never
/// invents a cooldown.
class V2OtpChallenge {
  const V2OtpChallenge({
    required this.challengeId,
    required this.expiresAt,
    this.resendAt,
  });

  final String challengeId;
  final DateTime expiresAt;
  final DateTime? resendAt;

  bool canResend(DateTime now) => resendAt == null || !now.isBefore(resendAt!);

  @override
  String toString() => 'V2OtpChallenge(<redacted>)';
}

/// The independent factor that proves the same account during recovery.
/// `{kind:clerk,sessionToken}` or `{kind:recovery_code,code}`.
class RecoveryProof {
  const RecoveryProof.clerk(String this.value) : kind = 'clerk';
  const RecoveryProof.recoveryCode(String this.value) : kind = 'recovery_code';

  final String kind;
  final String? value;

  Map<String, dynamic> toJson() => kind == 'clerk'
      ? {'kind': 'clerk', 'sessionToken': value}
      : {'kind': 'recovery_code', 'code': value};

  @override
  String toString() => 'RecoveryProof($kind, <redacted>)';
}

/// One-time recovery codes: shown once, never stored by the client.
class RecoveryCodesBatch {
  const RecoveryCodesBatch({required this.codes, required this.remainingCount});
  final List<String> codes;
  final int remainingCount;

  @override
  String toString() => 'RecoveryCodesBatch(<redacted>)';
}

/// Result of an operation that may replace the session pair.
class BundleResult {
  const BundleResult.replaced(MobileAuthSession this.session)
      : reauthenticationRequired = false;
  const BundleResult.reauthenticationRequired()
      : session = null,
        reauthenticationRequired = true;
  final MobileAuthSession? session;
  final bool reauthenticationRequired;
}

/// Security Center data and mutations (bearer calls).
abstract interface class AccountSecurityRepository {
  /// `POST /auth/reauth/password`. Throws `invalid_credentials` (neutral) or
  /// `rate_limited`.
  Future<ReauthProof> reauthWithPassword({
    required String password,
    required ReauthPurpose purpose,
  });

  /// `GET /me/security`.
  Future<AccountSecuritySnapshot> loadSecurity();

  /// `GET /me/sessions`.
  Future<List<DeviceSession>> listSessions();

  /// `DELETE /me/sessions/{id}` (204, idempotent). A self-revoke is the
  /// caller's business (local logout).
  Future<void> revokeSession(String id);

  /// `POST /me/sessions/revoke-others` with exactly one of [proof] (password,
  /// purpose `session_revoke`) or [clerkSessionToken] (fresh step-up).
  Future<int> revokeOtherSessions({
    ReauthProof? proof,
    String? clerkSessionToken,
  });

  /// Contract 38a7d01 (Profile A): `POST /auth/phone/password/change`
  /// `{reauthProof,newPassword}` (proof purpose `password_change`; the current
  /// password is NOT sent again) -> 200 `{session}`.
  Future<BundleResult> changePassword({
    required ReauthProof proof,
    required String newPassword,
  });

  /// `POST /auth/phone/change/request` (purpose `phone_change`).
  Future<V2OtpChallenge> requestPhoneChange({
    required String newPhone,
    required String locale,
    required ReauthProof proof,
  });

  /// `POST /me/sign-in-methods/phone/change` with the additive V2 proof.
  Future<SignInMethods> completePhoneChange({
    required String phone,
    required String challengeId,
    required String code,
    required ReauthProof proof,
  });

  /// `POST /auth/phone/recovery-codes/rotation/request` (purpose
  /// `recovery_code_enroll`).
  Future<V2OtpChallenge> requestRecoveryCodesRotation({
    required String locale,
    required ReauthProof proof,
  });

  /// `POST /auth/phone/recovery-codes/rotation/complete`. The plaintext codes
  /// are returned once and not kept anywhere by the client.
  Future<RecoveryCodesBatch> completeRecoveryCodesRotation({
    required String challengeId,
    required String code,
    required ReauthProof proof,
  });
}

/// Phone ownership / recovery OTP flows. Every call is an explicit user action;
/// nothing here is invoked on app start or on phone input.
abstract interface class PhoneOtpRepository {
  /// Bearer. `POST /auth/phone/verification/request`.
  Future<V2OtpChallenge> requestVerification({
    required String phone,
    required String locale,
  });

  /// Bearer. `POST /auth/phone/verification/complete` -> fresh authState.
  /// Throws `phone_claim_required` when the number belongs to someone else.
  Future<AuthState> completeVerification({
    required String challengeId,
    required String code,
  });

  /// `POST /auth/phone/claim/request` (bearer is sent when there is a session).
  Future<V2OtpChallenge> requestClaim({
    required String phone,
    required String locale,
  });

  /// attach (bearer + [proof]) -> authState; create -> new session.
  Future<AuthState> completeClaimAttach({
    required String challengeId,
    required String code,
    required ReauthProof proof,
  });

  Future<MobileAuthSession> completeClaimCreate({
    required String challengeId,
    required String code,
    required String newPassword,
    required String consentVersion,
  });

  /// Public, neutral. `POST /auth/phone/password/recovery/request`.
  Future<V2OtpChallenge> requestRecovery({
    required String phone,
    required String locale,
  });

  /// `POST /auth/phone/password/recovery/complete` -> new session (all old
  /// sessions are revoked server-side).
  Future<MobileAuthSession> completeRecovery({
    required String challengeId,
    required String code,
    required String newPassword,
    required RecoveryProof recoveryProof,
  });
}

/// Pure capability reads used by the Security Center (all default to hidden).
extension SecurityCapabilities on AuthState? {
  bool _cap(String name) =>
      this?.capabilities.allows(name, whenAbsent: false) ?? false;
  bool get canVerifyPhone => _cap('verifyPhone');
  bool get canChangePhone => _cap('changePhone');
  bool get canChangePassword => _cap('changePassword');
  bool get canRotateRecoveryCodes => _cap('recoveryCodes');
  bool get canDeleteWithPassword => _cap('deleteWithPassword');

  /// Not reported by the current server: hidden until the server declares them.
  bool get canRotateAccountKey => _cap('rotateAccountKey');
  bool get canRevokeOtherSessions => _cap('revokeOtherSessions');
}
