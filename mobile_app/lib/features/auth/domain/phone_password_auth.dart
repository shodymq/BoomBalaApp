import 'mobile_auth_session.dart';

/// A V2 phone+password step failed. [code] is the server's machine code from
/// `error.code` (or a client code: `network`, `session_storage`,
/// `bad_response`, `unknown`). The UI localises it; no user text lives here.
///
/// Known codes: `invalid_credentials`, `credential_unavailable`,
/// `validation_error`, `rate_limited`, `auth_temporarily_unavailable`,
/// `feature_unavailable`, `network`, `session_storage`, `bad_response`.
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

/// Password rules. The client enforces only the minimum length (counted in
/// Unicode code points); there are no composition rules and no trimming.
///
/// PROPOSED field names: the config contract (issue #11, blocker B4) is still
/// open. Parsing is tolerant so a different final shape only changes this file.
class PasswordPolicy {
  const PasswordPolicy({this.minLength = defaultMinLength, this.maxLength});

  static const defaultMinLength = 15;

  final int minLength;

  /// Null = the server did not state a maximum (N3 still open).
  final int? maxLength;

  static PasswordPolicy parse(Object? raw) {
    if (raw is! Map) return const PasswordPolicy();
    final min = raw['minLength'];
    final max = raw['maxLength'];
    return PasswordPolicy(
      // Never let a bad config weaken the floor below the contract minimum.
      minLength:
          min is int && min >= defaultMinLength ? min : defaultMinLength,
      maxLength: max is int && max > 0 ? max : null,
    );
  }
}

/// Global, account-independent flow switches for the Password Gateway.
/// Every flag defaults to false (hidden) when absent or malformed.
///
/// PROPOSED field names (B4 open): `loginEnabled`, `registrationEnabled`,
/// `resumeEnabled` (falls back to `loginEnabled`: resume rolls back with
/// login), `recoveryEnabled`, `verificationEnabled`, `passwordReauthEnabled`,
/// `passwordPolicy{minLength,maxLength}`.
class PhoneV2Config {
  const PhoneV2Config({
    this.loginEnabled = false,
    this.registrationEnabled = false,
    this.resumeEnabled = false,
    this.recoveryEnabled = false,
    this.verificationEnabled = false,
    this.passwordReauthEnabled = false,
    this.passwordPolicy = const PasswordPolicy(),
  });

  /// Everything off: used when the config can not be loaded.
  static const disabled = PhoneV2Config();

  final bool loginEnabled;
  final bool registrationEnabled;
  final bool resumeEnabled;
  final bool recoveryEnabled;
  final bool verificationEnabled;
  final bool passwordReauthEnabled;
  final PasswordPolicy passwordPolicy;

  /// True when the Gateway has anything to offer.
  bool get anyFlowEnabled =>
      loginEnabled || registrationEnabled || resumeEnabled;

  static PhoneV2Config parse(Object? raw) {
    if (raw is! Map) return disabled;
    bool flag(String key) => raw[key] == true;
    final login = flag('loginEnabled');
    return PhoneV2Config(
      loginEnabled: login,
      registrationEnabled: flag('registrationEnabled'),
      resumeEnabled: raw.containsKey('resumeEnabled')
          ? flag('resumeEnabled')
          : login,
      recoveryEnabled: flag('recoveryEnabled'),
      verificationEnabled: flag('verificationEnabled'),
      passwordReauthEnabled: flag('passwordReauthEnabled'),
      passwordPolicy: PasswordPolicy.parse(raw['passwordPolicy']),
    );
  }
}

/// Outcome of a successful registration. [recoveryHandle] is present only in
/// the 201 response and must be shown to the user before onboarding continues.
class PhonePasswordRegistration {
  const PhonePasswordRegistration({
    required this.session,
    this.recoveryHandle,
  });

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
  });

  Future<MobileAuthSession> login({
    required String phone,
    required String password,
  });

  Future<MobileAuthSession> resume({
    required String recoveryHandle,
    required String password,
  });
}
