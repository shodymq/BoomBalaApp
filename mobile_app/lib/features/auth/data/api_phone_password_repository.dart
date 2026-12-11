import '../../../core/api/api_client.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/phone_password_auth.dart';
import 'mobile_auth_api_models.dart';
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
  })  : _apiClient = apiClient,
        _sessionStorage = sessionStorage,
        _now = now ?? DateTime.now;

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
  }) async {
    final response = await _post('$_base/register', {
      'phone': phone,
      'password': password,
      'consentVersion': consentVersion,
    });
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
    final response = await _post('$_base/login', {
      'phone': phone,
      'password': password,
    });
    return _adopt(response);
  }

  @override
  Future<MobileAuthSession> resume({
    required String recoveryHandle,
    required String password,
  }) async {
    final response = await _post('$_base/resume', {
      'recoveryHandle': recoveryHandle,
      'password': password,
    });
    return _adopt(response);
  }

  Future<ApiClientResponse> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final ApiClientResponse response;
    try {
      response = await _apiClient.postJson(path, body: body);
    } catch (_) {
      // Timeout, no route, TLS... The request may or may not have reached the
      // server; the caller keeps the user's input and lets them retry.
      throw const PhonePasswordException('network');
    }
    if (!response.isSuccess) throw _failure(response);
    return response;
  }

  Future<MobileAuthSession> _adopt(ApiClientResponse response) async {
    final body = response.jsonBody;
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
      final rawRetry = error['retryAfterSeconds'];
      if (rawRetry is int && rawRetry > 0) retryAfter = rawRetry;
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
