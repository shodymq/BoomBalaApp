import 'mobile_auth_session.dart';

/// A V2 phone+password step failed. [code] is the server's machine code from
/// `error.code` (or a client code: `network`, `session_storage`,
/// `bad_response`, `unknown`). The UI localises it; no user text lives here.
///
/// Known codes: `invalid_credentials`, `credential_unavailable`,
/// `validation_error`, `rate_limited`, `auth_temporarily_unavailable`,
/// `feature_unavailable`, `session_displaced`, `network`, `session_storage`,
/// `bad_response`.
class PhonePasswordException implements Exception {
  const PhonePasswordException(
    this.code, {
    this.retryAfterSeconds,
    this.statusCode,
  });

  final String code;

  /// From `error.retryAfterSeconds` (the client does not see headers).
  final int? retryAfterSeconds;
  final int? statusCode;

  @override
  String toString() => 'PhonePasswordException($code)';
}

/// Password rules. The client enforces only a length range (Unicode code
/// points, defaults 12..128 from the owner decision); there are no composition
/// rules, no trimming and no normalization: the string goes to the server
/// exactly as typed and the server is authoritative.
///
/// Real values come from `phoneV2.passwordPolicy` in the public config.
class PasswordPolicy {
  const PasswordPolicy({
    this.minLength = defaultMinLength,
    this.maxLength = defaultMaxLength,
  });

  static const defaultMinLength = 12;
  static const defaultMaxLength = 128;

  final int minLength;
  final int maxLength;

  static PasswordPolicy parse(Object? raw) {
    if (raw is! Map) return const PasswordPolicy();
    final min = raw['minLength'];
    final max = raw['maxLength'];
    // Never let a bad config weaken the floor below the owner's minimum.
    final minLength =
        min is int && min >= defaultMinLength ? min : defaultMinLength;
    final maxLength = max is int && max >= minLength
        ? max
        : (minLength > defaultMaxLength ? minLength : defaultMaxLength);
    return PasswordPolicy(minLength: minLength, maxLength: maxLength);
  }
}

/// Global, account-independent flow switches for the Password Gateway, read
/// from the additive `phoneV2` block of `GET /auth/phone/config`:
/// `phoneV2:{registrationEnabled, loginEnabled, resumeEnabled,
/// recoveryEnabled, verificationEnabled, passwordReauthEnabled,
/// otpTransports, passwordPolicy, minClientVersion?}`.
///
/// No `phoneV2` block (older backend) => [present] is false and every V2 entry
/// point stays hidden. Missing/malformed flags are false. Pausing
/// registration never hides login/resume.
class PhoneV2Config {
  const PhoneV2Config({
    this.present = true,
    this.loginEnabled = false,
    this.registrationEnabled = false,
    this.resumeEnabled = false,
    this.recoveryEnabled = false,
    this.verificationEnabled = false,
    this.passwordReauthEnabled = false,
    this.otpTransports = const [],
    this.passwordPolicy = const PasswordPolicy(),
    this.minClientVersion,
  });

  /// Everything off / no block: used when the config can not be loaded.
  static const disabled = PhoneV2Config(present: false);

  final bool present;
  final bool loginEnabled;
  final bool registrationEnabled;
  final bool resumeEnabled;
  final bool recoveryEnabled;
  final bool verificationEnabled;
  final bool passwordReauthEnabled;
  final List<String> otpTransports;
  final PasswordPolicy passwordPolicy;

  /// Not enforced client-side yet (needs an agreed comparison at acceptance).
  final String? minClientVersion;

  /// True when the Gateway has anything to offer.
  bool get anyFlowEnabled =>
      present && (loginEnabled || registrationEnabled || resumeEnabled);

  /// [raw] is the whole `/auth/phone/config` body.
  static PhoneV2Config parse(Object? raw) {
    if (raw is! Map) return disabled;
    final block = raw['phoneV2'];
    if (block is! Map) return disabled;
    bool flag(String key) => block[key] == true;
    final login = flag('loginEnabled');
    final transports = block['otpTransports'];
    final minVersion = block['minClientVersion'];
    return PhoneV2Config(
      loginEnabled: login,
      registrationEnabled: flag('registrationEnabled'),
      resumeEnabled:
          block.containsKey('resumeEnabled') ? flag('resumeEnabled') : login,
      recoveryEnabled: flag('recoveryEnabled'),
      verificationEnabled: flag('verificationEnabled'),
      passwordReauthEnabled: flag('passwordReauthEnabled'),
      otpTransports: transports is List
          ? List.unmodifiable(transports.whereType<String>())
          : const [],
      passwordPolicy: PasswordPolicy.parse(block['passwordPolicy']),
      minClientVersion:
          minVersion is String && minVersion.isNotEmpty ? minVersion : null,
    );
  }
}

/// Outcome of a successful registration. [recoveryHandle] is present only in
/// the 201 response and must be shown to the user before onboarding continues.
class PhonePasswordRegistration {
  const PhonePasswordRegistration({required this.session, this.recoveryHandle});

  final MobileAuthSession session;
  final String? recoveryHandle;
}

/// Phone + password endpoints. Implementations persist the session through
/// the one `MobileAuthSessionStorage`, never retry on their own, and never log
/// phone numbers, passwords, handles or tokens.
abstract interface class PhonePasswordRepository {
  Future<PhoneV2Config> config();

  Future<PhonePasswordRegistration> register({
    required String phone,
    required String password,
    required String consentVersion,
    Map<String, Object?>? extras,
  });

  Future<MobileAuthSession> login({
    required String phone,
    required String password,
  });

  Future<MobileAuthSession> resume({
    required String recoveryHandle,
    required String password,
  });

  /// `POST /auth/phone/password/handle/rotate` (bearer + fresh `reauthProof`
  /// of purpose `handle_rotate`). Returns the new key, shown once. Interface
  /// only in this change: no screen calls it yet.
  Future<String> rotateRecoveryHandle({required String reauthProof});
}
