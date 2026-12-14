/// Server-reported phone state of the signed-in account (Auth V2 contract §2).
enum PhoneStatus { absent, unverified, verified }

/// Server-calculated UI hints (`verifyPhone`, `changePhone`, ...). They are
/// NOT authorization: the server enforces every capability itself.
///
/// A name that is missing from the map means "the server did not say"
/// (an older backend). [allows] makes that explicit at every call site.
class AuthCapabilities {
  const AuthCapabilities([this.values = const {}]);

  final Map<String, bool> values;

  /// [whenAbsent] is the answer for a capability the server did not report.
  bool allows(String name, {required bool whenAbsent}) =>
      values[name] ?? whenAbsent;

  /// Tolerant: non-bool entries are dropped, a non-map yields null.
  static AuthCapabilities? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final out = <String, bool>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is String && value is bool) out[key] = value;
    }
    return AuthCapabilities(Map.unmodifiable(out));
  }

  Map<String, bool> toJson() => Map<String, bool>.of(values);

  @override
  bool operator ==(Object other) =>
      other is AuthCapabilities && _mapEquals(values, other.values);

  @override
  int get hashCode => Object.hashAllUnordered(
        values.entries.map((e) => Object.hash(e.key, e.value)),
      );

  static bool _mapEquals(Map<String, bool> a, Map<String, bool> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }
}

/// `authState:{phoneStatus,hasPassword,capabilities}` from login/register/
/// refresh/`/auth/me`. A cached copy is only a hint for the UI; it is
/// overwritten by every sign-in, refresh and `/auth/me`.
class AuthState {
  const AuthState({
    required this.phoneStatus,
    required this.hasPassword,
    this.capabilities = const AuthCapabilities(),
    this.phoneVerificationDeadlineAt,
  });

  /// Server-declared deadline to verify the phone (RFC 3339, normalised to
  /// UTC). Present only for an active no-OTP-launch account with an approved
  /// transition. Display only: the client never counts days or enforces it.
  final DateTime? phoneVerificationDeadlineAt;

  final PhoneStatus phoneStatus;
  final bool hasPassword;
  final AuthCapabilities capabilities;

  /// Returns null for anything that is not a usable object (never throws), so
  /// a malformed field can not break sign-in. Unknown extra keys are ignored.
  static AuthState? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final status = _parseStatus(raw['phoneStatus']);
    if (status == null) return null;
    final hasPassword = raw['hasPassword'];
    return AuthState(
      phoneStatus: status,
      hasPassword: hasPassword is bool ? hasPassword : false,
      capabilities: AuthCapabilities.tryParse(raw['capabilities']) ??
          const AuthCapabilities(),
      phoneVerificationDeadlineAt: parseDeadline(
        raw['phoneVerificationDeadlineAt'],
      ),
    );
  }

  /// Anything that is not a valid timestamp string (null, number, junk, empty)
  /// is "no deadline".
  static DateTime? parseDeadline(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw.trim());
    return parsed?.toUtc();
  }

  static PhoneStatus? _parseStatus(Object? value) {
    if (value is! String) return null;
    for (final status in PhoneStatus.values) {
      if (status.name == value) return status;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'phoneStatus': phoneStatus.name,
        'hasPassword': hasPassword,
        'capabilities': capabilities.toJson(),
        if (phoneVerificationDeadlineAt != null)
          'phoneVerificationDeadlineAt':
              phoneVerificationDeadlineAt!.toUtc().toIso8601String(),
      };

  @override
  bool operator ==(Object other) =>
      other is AuthState &&
      other.phoneStatus == phoneStatus &&
      other.hasPassword == hasPassword &&
      other.capabilities == capabilities &&
      other.phoneVerificationDeadlineAt == phoneVerificationDeadlineAt;

  @override
  int get hashCode => Object.hash(
        phoneStatus,
        hasPassword,
        capabilities,
        phoneVerificationDeadlineAt,
      );
}
