import 'package:flutter/foundation.dart';

import '../../../core/api/retry_after.dart';
import '../../../core/api/api_client.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/phone_password_auth.dart';
import 'mobile_auth_api_models.dart';
import 'mobile_auth_authorization.dart';
import 'mobile_auth_session_storage.dart';

/// `/auth/phone/password/*` over the one [ApiClient].
///
/// * Request bodies are camelCase; the response is the existing snake_case
///   `MobileAuthResponse` plus a camelCase `authState`.
/// * The session is saved through the shared [MobileAuthSessionStorage] (one
///   store, one epoch): a failed save is `session_storage`, never a success.
/// * No automatic retry (Argon2id cost and quotas), and nothing here logs: no
///   phone, password, recovery handle or token ever reaches a log line.
/// * Errors are told apart by `error.code`, never by HTTP status alone (the
///   disabled-capability 404 `feature_unavailable` is an ordinary 404).
class ApiPhonePasswordRepository implements PhonePasswordRepository {
  ApiPhonePasswordRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
    DateTime Function()? now,
    String? clientPlatform,
    String? clientLabel,
  })  : _apiClient = apiClient,
        _sessionStorage = sessionStorage,
        _now = now ?? DateTime.now,
        _platform = clientPlatform ?? currentClientPlatform(),
        _label = sanitizeClientLabel(clientLabel);

  final String _platform;
  final String? _label;

  /// `android` / `ios` / `web` / `other`: the allowlist the server accepts.
  static String currentClientPlatform() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'other';
    }
  }

  /// <=40 chars of letters/digits/space/-/_ ; anything else is dropped. Null
  /// when nothing usable is left (the server then uses a neutral label).
  static String? sanitizeClientLabel(String? raw) {
    if (raw == null) return null;
    var v = raw.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim();
    if (v.length > 40) v = v.substring(0, 40).trim();
    return v.isEmpty ? null : v;
  }

  /// Not trusted identity: interface metadata only (no IMEI, no IP).
  Map<String, String> _createHeaders() => {
        'X-Client-Platform': _platform,
        if (_label != null) 'X-Client-Label': _label,
      };

  final ApiClient _apiClient;
  final MobileAuthSessionStorage _sessionStorage;
  final DateTime Function() _now;

  static const _configPath = '/auth/phone/config';
  static const _base = '/auth/phone/password';

  @override
  Future<PhoneV2Config> config() async {
    final ApiClientResponse response;
    try {
      response = await _apiClient.getJson(_configPath);
    } catch (_) {
      throw const PhonePasswordException('network');
    }
    if (!response.isSuccess) throw _failure(response);
    final body = response.jsonBody;
    if (body == null) throw const PhonePasswordException('bad_response');
    return PhoneV2Config.parse(body);
  }

  @override
  Future<PhonePasswordRegistration> register({
    required String phone,
    required String password,
    required String consentVersion,
    Map<String, Object?>? extras,
  }) async {
    final response = await _post(
        '$_base/register',
        {
          'phone': phone,
          'password': password,
          'consentVersion': consentVersion,
          if (extras != null) ...extras,
        },
        headers: _createHeaders());
    final session = await _adopt(response);
    final handle = response.jsonBody?['recoveryHandle'];
    return PhonePasswordRegistration(
      session: session,
      recoveryHandle: handle is String && handle.isNotEmpty ? handle : null,
    );
  }

  @override
  Future<MobileAuthSession> login({
    required String phone,
    required String password,
  }) async {
    final response = await _post(
        '$_base/login',
        {
          'phone': phone,
          'password': password,
        },
        headers: _createHeaders());
    return _adopt(response);
  }

  @override
  Future<MobileAuthSession> resume({
    required String recoveryHandle,
    required String password,
  }) async {
    final response = await _post(
        '$_base/resume',
        {
          'recoveryHandle': recoveryHandle,
          'password': password,
        },
        headers: _createHeaders());
    return _adopt(response);
  }

  @override
  Future<String> rotateRecoveryHandle({required String reauthProof}) async {
    final session = await _sessionStorage.readFreshSession();
    if (session == null) throw const PhonePasswordException('network');
    final response = await _post(
        '$_base/handle/rotate',
        {
          'reauthProof': reauthProof,
        },
        headers: buildMobileAuthAuthorizationHeader(session));
    final handle = response.jsonBody?['recoveryHandle'];
    if (handle is! String || handle.isEmpty) {
      throw const PhonePasswordException('bad_response');
    }
    return handle;
  }

  Future<ApiClientResponse> _post(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    final ApiClientResponse response;
    try {
      response = await _apiClient.postJson(path, body: body, headers: headers);
    } catch (_) {
      // Timeout, no route, TLS... The request may or may not have reached the
      // server; the caller keeps the user's input and lets them retry.
      throw const PhonePasswordException('network');
    }
    if (!response.isSuccess) throw _failure(response);
    return response;
  }

  Future<MobileAuthSession> _adopt(ApiClientResponse response) async {
    final raw = response.jsonBody;
    if (raw != null && raw['reauthenticationRequired'] == true) {
      // The operation succeeded but there is no usable replacement pair.
      throw const PhonePasswordException('reauthentication_required');
    }
    // Flat MobileAuthResponse or {session: ...}; both are accepted.
    final body = unwrapSessionBody(raw);
    if (body == null) throw const PhonePasswordException('bad_response');
    final MobileAuthSession session;
    try {
      session = TokenResponseDto.fromJson(body).toDomain(verifiedAt: _now());
    } catch (_) {
      throw const PhonePasswordException('bad_response');
    }
    if (session.accessToken.isEmpty ||
        session.refreshToken.isEmpty ||
        session.user == null ||
        session.user!.id.isEmpty) {
      throw const PhonePasswordException('bad_response');
    }
    try {
      await _sessionStorage.saveSession(session);
    } on SessionPersistenceException {
      throw const PhonePasswordException('session_storage');
    }
    return session;
  }

  static PhonePasswordException _failure(ApiClientResponse response) {
    final status = response.statusCode;
    final error = response.jsonBody?['error'];
    String? code;
    int? retryAfter;
    if (error is Map) {
      final rawCode = error['code'];
      if (rawCode is String && rawCode.isNotEmpty) code = rawCode;
      retryAfter = retryAfterSecondsFromError(error);
    }
    if (code == null) {
      // A proxy/gateway answer without our error envelope.
      if (status == 429) code = 'rate_limited';
      if (status == 503) code = 'auth_temporarily_unavailable';
    }
    return PhonePasswordException(
      code ?? 'unknown',
      retryAfterSeconds: retryAfter,
      statusCode: status,
    );
  }
}
