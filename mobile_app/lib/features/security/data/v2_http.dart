import '../../../core/api/api_client.dart';
import '../../auth/data/mobile_auth_authorization.dart';
import '../../auth/data/mobile_auth_session_storage.dart';
import '../domain/account_security.dart';

/// Shared transport for the Auth V2 security / OTP calls.
///
/// * Bearer comes from [MobileAuthSessionStorage.readFreshSession] (the ONE
///   refresh coordinator); nothing here refreshes or stores tokens itself.
/// * No automatic retries. A mutation whose answer was lost is reported as
///   `outcomeUnknown`; the caller reconciles with ONE bounded sync.
/// * Errors carry only the contract `error.code`; bodies, URLs and bearer
///   values are never copied into an exception or a log.
class V2Http {
  V2Http({
    required ApiClient apiClient,
    required this.sessionStorage,
    DateTime Function()? now,
    this.onUnauthorized,
  })  : _api = apiClient,
        now = now ?? DateTime.now;

  final ApiClient _api;
  final MobileAuthSessionStorage sessionStorage;
  final DateTime Function() now;

  /// An authenticated call came back 401 for a reason other than a rejected
  /// credential/proof: the session may be dead. The app reconciles ONCE.
  Future<void> Function()? onUnauthorized;

  static const _credentialCodes = {
    'invalid_credentials',
    'invalid_or_expired_proof',
  };

  Future<Map<String, String>> bearer() async {
    final session = await sessionStorage.readFreshSession();
    if (session == null) throw const AccountSecurityException('not_signed_in');
    return buildMobileAuthAuthorizationHeader(session);
  }

  Future<ApiClientResponse> get(String path, {bool authed = true}) =>
      _send(authed, mutation: false, (h) => _api.getJson(path, headers: h));

  Future<ApiClientResponse> post(
    String path,
    Map<String, dynamic> body, {
    bool authed = true,
    bool tryBearer = false,
    Map<String, String>? headers,
  }) =>
      _send(
        authed,
        tryBearer: tryBearer,
        extra: headers,
        mutation: true,
        (h) => _api.postJson(path, body: body, headers: h),
      );

  Future<ApiClientResponse> delete(String path) =>
      _send(true, mutation: true, (h) => _api.deleteJson(path, headers: h));

  Future<ApiClientResponse> _send(
    bool authed,
    Future<ApiClientResponse> Function(Map<String, String>? headers) call, {
    required bool mutation,
    bool tryBearer = false,
    Map<String, String>? extra,
  }) async {
    Map<String, String>? headers;
    if (authed) {
      headers = await bearer();
    } else if (tryBearer) {
      try {
        headers = await bearer();
      } on AccountSecurityException {
        headers = null;
      }
    }
    if (extra != null) headers = {...?headers, ...extra};
    final ApiClientResponse response;
    try {
      response = await call(headers);
    } catch (_) {
      throw AccountSecurityException('network', outcomeUnknown: mutation);
    }
    if (response.isSuccess) return response;
    final failure = failureOf(response);
    if (authed &&
        response.statusCode == 401 &&
        !_credentialCodes.contains(failure.code)) {
      final hook = onUnauthorized;
      if (hook != null) {
        try {
          await hook();
        } catch (_) {}
      }
    }
    throw failure;
  }

  static AccountSecurityException failureOf(ApiClientResponse response) {
    final status = response.statusCode;
    final error = response.jsonBody?['error'];
    String? code;
    int? retryAfter;
    if (error is Map) {
      final rawCode = error['code'];
      if (rawCode is String && rawCode.isNotEmpty) code = rawCode;
      final rawRetry = error['retryAfterSeconds'];
      if (rawRetry is int && rawRetry > 0) retryAfter = rawRetry;
    }
    code ??= switch (status) {
      401 => 'unauthorized',
      429 => 'rate_limited',
      503 => 'auth_temporarily_unavailable',
      _ => 'unknown',
    };
    return AccountSecurityException(
      code,
      retryAfterSeconds: retryAfter,
      statusCode: status,
    );
  }

  /// `{challengeId, expiresInSeconds, resendAfterSeconds?}`.
  V2OtpChallenge challengeFrom(ApiClientResponse response) {
    final body = response.jsonBody;
    final id = body?['challengeId'];
    final ttl = body?['expiresInSeconds'];
    if (id is! String || id.isEmpty || ttl is! int || ttl <= 0) {
      throw const AccountSecurityException('bad_response');
    }
    final resend = body?['resendAfterSeconds'];
    final at = now();
    return V2OtpChallenge(
      challengeId: id,
      expiresAt: at.add(Duration(seconds: ttl)),
      resendAt: resend is int && resend > 0
          ? at.add(Duration(seconds: resend))
          : null,
    );
  }
}
