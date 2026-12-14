import '../../../core/api/api_client.dart';
import '../../auth/data/mobile_auth_session_storage.dart';
import '../../auth/data/session_bundle.dart';
import '../../auth/domain/auth_state.dart';
import '../../auth/domain/mobile_auth_session.dart';
import '../domain/account_security.dart';
import 'v2_http.dart';

class ApiPhoneOtpRepository implements PhoneOtpRepository {
  ApiPhoneOtpRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
    DateTime Function()? now,
    Future<void> Function()? onUnauthorized,
    this.clientPlatform = 'other',
    this.clientLabel,
  })  : _storage = sessionStorage,
        _http = V2Http(
          apiClient: apiClient,
          sessionStorage: sessionStorage,
          now: now,
          onUnauthorized: onUnauthorized,
        );

  final MobileAuthSessionStorage _storage;
  final V2Http _http;
  final String clientPlatform;
  final String? clientLabel;

  DateTime get _now => _http.now();

  Map<String, String> get _createHeaders => {
        'X-Client-Platform': clientPlatform,
        if (clientLabel != null && clientLabel!.isNotEmpty)
          'X-Client-Label': clientLabel!,
      };

  @override
  Future<V2OtpChallenge> requestVerification({
    required String phone,
    required String locale,
  }) async =>
      _http.challengeFrom(
        await _http.post('/auth/phone/verification/request', {
          'phone': phone,
          'locale': locale,
        }),
      );

  @override
  Future<AuthState> completeVerification({
    required String challengeId,
    required String code,
  }) async {
    final epoch = _storage.epoch;
    final response = await _http.post('/auth/phone/verification/complete', {
      'challengeId': challengeId,
      'code': code,
    });
    return _cacheAuthState(response, epoch);
  }

  Future<AuthState> _cacheAuthState(
    ApiClientResponse response,
    int epoch,
  ) async {
    final state = AuthState.tryParse(response.jsonBody?['authState']);
    if (state == null) throw const AccountSecurityException('bad_response');
    try {
      await _storage.updateAuthState(state, epochAtRequest: epoch);
    } on SessionSupersededException {
      throw const AccountSecurityException('operation_conflict');
    } on SessionPersistenceException {
      // The server-side change is done; the next /auth/me refreshes the cache.
    }
    return state;
  }

  @override
  Future<V2OtpChallenge> requestClaim({
    required String phone,
    required String locale,
  }) async =>
      _http.challengeFrom(
        await _http.post(
          '/auth/phone/claim/request',
          {'phone': phone, 'locale': locale},
          authed: false,
          tryBearer: true,
        ),
      );

  @override
  Future<AuthState> completeClaimAttach({
    required String challengeId,
    required String code,
    required ReauthProof proof,
  }) async {
    final epoch = _storage.epoch;
    final response = await _http.post('/auth/phone/claim/complete', {
      'challengeId': challengeId,
      'code': code,
      'mode': 'attach',
      'reauthProof': proof.consume(ReauthPurpose.phoneChange, _now),
    });
    return _cacheAuthState(response, epoch);
  }

  @override
  Future<MobileAuthSession> completeClaimCreate({
    required String challengeId,
    required String code,
    required String newPassword,
    required String consentVersion,
  }) async {
    final response = await _http.post(
      '/auth/phone/claim/complete',
      {
        'challengeId': challengeId,
        'code': code,
        'mode': 'create',
        'newPassword': newPassword,
        'consentVersion': consentVersion,
      },
      authed: false,
      headers: _createHeaders,
    );
    return _newSession(response);
  }

  @override
  Future<V2OtpChallenge> requestRecovery({
    required String phone,
    required String locale,
  }) async =>
      _http.challengeFrom(
        await _http.post(
            '/auth/phone/password/recovery/request',
            {
              'phone': phone,
              'locale': locale,
            },
            authed: false),
      );

  @override
  Future<MobileAuthSession> completeRecovery({
    required String challengeId,
    required String code,
    required String newPassword,
    required RecoveryProof recoveryProof,
  }) async {
    final response = await _http.post(
      '/auth/phone/password/recovery/complete',
      {
        'challengeId': challengeId,
        'code': code,
        'newPassword': newPassword,
        'recoveryProof': recoveryProof.toJson(),
      },
      authed: false,
      headers: _createHeaders,
    );
    return _newSession(response);
  }

  /// A brand-new sign-in (claim create / recovery): all earlier sessions are
  /// gone, so this starts a new epoch exactly like a login.
  Future<MobileAuthSession> _newSession(ApiClientResponse response) async {
    final outcome = parseSessionBundle(response.jsonBody, now: _now);
    final session = outcome?.session;
    if (session == null) throw const AccountSecurityException('bad_response');
    try {
      await _storage.saveSession(session);
    } on SessionPersistenceException {
      throw const AccountSecurityException('session_storage');
    }
    return session;
  }
}
