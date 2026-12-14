import 'auth_state.dart';
import 'mobile_auth_user.dart';

class MobileAuthSession {
  const MobileAuthSession({
    required this.user,
    this.phone,
    this.email,
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    this.accessExpiresAt,
    this.refreshExpiresAt,
    required this.verifiedAt,
    this.authState,
  });

  final MobileAuthUser? user;
  final String? phone;
  final String? email;
  final String accessToken;
  final String refreshToken;
  final String tokenType;
  final DateTime? accessExpiresAt;
  final DateTime? refreshExpiresAt;
  final DateTime verifiedAt;

  /// Cached hint only (Auth V2); the server is the source of truth and every
  /// sign-in, refresh and `/auth/me` overwrites it. Null for legacy sessions.
  final AuthState? authState;

  /// The stable identifier of a session: `user.id`. A V2 session in the
  /// `unverified` state has neither phone nor email.
  String? get accountId => user?.id;

  MobileAuthSession copyWith({
    MobileAuthUser? user,
    String? phone,
    String? email,
    String? accessToken,
    String? refreshToken,
    String? tokenType,
    DateTime? accessExpiresAt,
    DateTime? refreshExpiresAt,
    DateTime? verifiedAt,
    AuthState? authState,
    bool clearAuthState = false,
    bool clearAccessExpiresAt = false,
    bool clearRefreshExpiresAt = false,
    bool clearPhone = false,
    bool clearEmail = false,
  }) {
    return MobileAuthSession(
      user: user ?? this.user,
      phone: clearPhone ? null : phone ?? this.phone,
      email: clearEmail ? null : email ?? this.email,
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      tokenType: tokenType ?? this.tokenType,
      accessExpiresAt: clearAccessExpiresAt
          ? null
          : accessExpiresAt ?? this.accessExpiresAt,
      refreshExpiresAt: clearRefreshExpiresAt
          ? null
          : refreshExpiresAt ?? this.refreshExpiresAt,
      verifiedAt: verifiedAt ?? this.verifiedAt,
      authState: clearAuthState ? null : authState ?? this.authState,
    );
  }
}
