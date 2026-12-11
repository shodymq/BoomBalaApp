import '../domain/auth_state.dart';
import '../domain/mobile_auth_user.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/otp_challenge.dart';

class OtpRequestResponseDto {
  const OtpRequestResponseDto({
    required this.verificationId,
    required this.expiresInSeconds,
    required this.resendAfterSeconds,
  });

  final String verificationId;
  final int expiresInSeconds;
  final int resendAfterSeconds;

  factory OtpRequestResponseDto.fromJson(Map<String, dynamic> json) {
    return OtpRequestResponseDto(
      verificationId: json['verification_id'] as String,
      expiresInSeconds: json['expires_in_seconds'] as int,
      resendAfterSeconds: (json['resend_after_seconds'] as int?) ?? 60,
    );
  }

  OtpChallenge toDomain({
    required String phone,
    required DateTime requestedAt,
  }) {
    return OtpChallenge(
      phone: phone,
      verificationId: verificationId,
      expiresIn: Duration(seconds: expiresInSeconds),
      requestedAt: requestedAt,
      resendAfter: Duration(seconds: resendAfterSeconds),
    );
  }
}

class TokenResponseDto {
  const TokenResponseDto({
    required this.accessToken,
    required this.refreshToken,
    required this.tokenType,
    required this.expiresInSeconds,
    required this.refreshExpiresInSeconds,
    required this.user,
    this.authState,
  });

  final String accessToken;
  final String refreshToken;
  final String tokenType;
  final int expiresInSeconds;
  final int refreshExpiresInSeconds;
  final MobileAuthUserDto user;

  /// camelCase (Auth V2); tokens above stay snake_case. Null when the server
  /// omits it or sends garbage.
  final AuthState? authState;

  factory TokenResponseDto.fromJson(Map<String, dynamic> json) {
    return TokenResponseDto(
      accessToken: json['access_token'] as String,
      refreshToken: json['refresh_token'] as String,
      tokenType: (json['token_type'] as String?) ?? 'bearer',
      expiresInSeconds: (json['expires_in_seconds'] as int?) ?? 0,
      refreshExpiresInSeconds:
          (json['refresh_expires_in_seconds'] as int?) ?? 0,
      user: MobileAuthUserDto.fromJson(json['user'] as Map<String, dynamic>),
      authState: AuthState.tryParse(json['authState']),
    );
  }

  MobileAuthSession toDomain({
    required DateTime verifiedAt,
  }) {
    final accessExpiresAt = expiresInSeconds > 0
        ? verifiedAt.add(Duration(seconds: expiresInSeconds))
        : null;
    final refreshExpiresAt = refreshExpiresInSeconds > 0
        ? verifiedAt.add(Duration(seconds: refreshExpiresInSeconds))
        : null;

    return MobileAuthSession(
      user: user.toDomain(),
      phone: user.phone,
      email: user.email,
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: tokenType,
      accessExpiresAt: accessExpiresAt,
      refreshExpiresAt: refreshExpiresAt,
      verifiedAt: verifiedAt,
      authState: authState,
    );
  }
}

class MobileAuthUserDto {
  const MobileAuthUserDto({
    required this.id,
    this.phone,
    this.email,
  });

  final String id;
  final String? phone;
  final String? email;

  factory MobileAuthUserDto.fromJson(Map<String, dynamic> json) {
    return MobileAuthUserDto(
      id: json['id'] as String,
      phone: json['phone'] as String?,
      email: json['email'] as String?,
    );
  }

  MobileAuthUser toDomain() {
    return MobileAuthUser(
      id: id,
      phone: phone,
      email: email,
    );
  }
}

/// V2 completions answer either with the flat `MobileAuthResponse` (+
/// `authState`) or, for verification/claim-attach/phone-change, with
/// `{session: MobileAuthResponse + authState}`. Returns the flat map, or null
/// when the body carries no session (e.g. `reauthenticationRequired`).
Map<String, dynamic>? unwrapSessionBody(Map<String, dynamic>? body) {
  if (body == null) return null;
  final nested = body['session'];
  if (nested is Map<String, dynamic>) return nested;
  if (body.containsKey('access_token')) return body;
  return null;
}
