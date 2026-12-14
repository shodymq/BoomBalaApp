import '../../../core/api/api_client.dart';
import '../../auth/data/api_sign_in_methods_repository.dart';
import '../../auth/data/mobile_auth_session_storage.dart';
import '../../auth/data/session_bundle.dart';
import '../../auth/domain/sign_in_methods.dart';
import '../domain/account_security.dart';
import 'v2_http.dart';

class ApiAccountSecurityRepository implements AccountSecurityRepository {
  ApiAccountSecurityRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
    DateTime Function()? now,
    Future<void> Function()? onUnauthorized,
  }) : _storage = sessionStorage,
       _http = V2Http(
         apiClient: apiClient,
         sessionStorage: sessionStorage,
         now: now,
         onUnauthorized: onUnauthorized,
       );

  final MobileAuthSessionStorage _storage;
  final V2Http _http;

  DateTime get _now => _http.now();

  @override
  Future<ReauthProof> reauthWithPassword({
    required String password,
    required ReauthPurpose purpose,
  }) async {
    final response = await _http.post('/auth/reauth/password', {
      'password': password,
      'purpose': purpose.wire,
    });
    final body = response.jsonBody;
    final proof = body?['reauthProof'];
    final ttl = body?['expiresInSeconds'];
    if (proof is! String || proof.isEmpty || ttl is! int || ttl <= 0) {
      throw const AccountSecurityException('bad_response');
    }
    return ReauthProof(
      value: proof,
      purpose: purpose,
      expiresAt: _now.add(Duration(seconds: ttl)),
    );
  }

  @override
  Future<AccountSecuritySnapshot> loadSecurity() async {
    final body = (await _http.get('/me/security')).jsonBody;
    if (body == null) throw const AccountSecurityException('bad_response');
    final methods = body['signInMethods'];
    final SignInMethods signIn;
    if (methods is Map<String, dynamic>) {
      signIn = _lenientMethods(methods);
    } else if (methods is List) {
      signIn = _lenientMethods({'identities': methods});
    } else {
      signIn = const SignInMethods(identities: []);
    }
    final codes = body['recoveryCodes'];
    RecoveryCodesInfo? info;
    if (codes is Map && codes['remainingCount'] is int) {
      final issued = codes['issuedAt'];
      info = RecoveryCodesInfo(
        remainingCount: codes['remainingCount'] as int,
        issuedAt: issued is String ? DateTime.tryParse(issued) : null,
      );
    }
    return AccountSecuritySnapshot(
      hasPassword: body['hasPassword'] == true,
      signInMethods: signIn,
      recoveryCodes: info,
    );
  }

  static SignInMethods _lenientMethods(Map<String, dynamic> raw) {
    try {
      return ApiSignInMethodsRepository.parseBody({
        'identities': raw['identities'] ?? const [],
        'phone': raw['phone'],
        'phoneSignIn': raw['phoneSignIn'],
      });
    } on SignInMethodsException {
      return const SignInMethods(identities: []);
    }
  }

  @override
  Future<List<DeviceSession>> listSessions() async {
    final body = (await _http.get('/me/sessions')).jsonBody;
    final items = body?['items'];
    if (items is! List) throw const AccountSecurityException('bad_response');
    final out = <DeviceSession>[];
    for (final item in items) {
      if (item is! Map) continue;
      final id = item['sessionId'];
      if (id is! String || id.isEmpty) continue;
      DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
      String? text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
      out.add(
        DeviceSession(
          id: id,
          isCurrent: item['current'] == true,
          platform: text(item['platform']),
          label: text(item['label']),
          createdAt: date(item['createdAt']),
          lastUsedAt: date(item['lastUsedAt']),
          expiresAt: date(item['expiresAt']),
        ),
      );
    }
    return out;
  }

  @override
  Future<void> revokeSession(String id) async {
    await _http.delete('/me/sessions/${Uri.encodeComponent(id)}');
  }

  @override
  Future<int> revokeOtherSessions({
    ReauthProof? proof,
    String? clerkSessionToken,
  }) async {
    if ((proof == null) == (clerkSessionToken == null)) {
      throw const AccountSecurityException('validation_error');
    }
    final body = <String, dynamic>{
      if (proof != null)
        'reauthProof': proof.consume(ReauthPurpose.sessionRevoke, _now),
      if (clerkSessionToken != null) 'clerkSessionToken': clerkSessionToken,
    };
    final response = await _http.post('/me/sessions/revoke-others', body);
    final count = response.jsonBody?['revokedCount'];
    return count is int ? count : 0;
  }

  @override
  Future<BundleResult> changePassword({
    required ReauthProof proof,
    required String newPassword,
  }) async {
    final epoch = _storage.epoch;
    final response = await _http.post('/auth/phone/password/change', {
      'reauthProof': proof.consume(ReauthPurpose.passwordChange, _now),
      'newPassword': newPassword,
    });
    return _applyBundle(response, epoch);
  }

  Future<BundleResult> _applyBundle(
    ApiClientResponse response,
    int epoch,
  ) async {
    final outcome = parseSessionBundle(response.jsonBody, now: _now);
    if (outcome == null) throw const AccountSecurityException('bad_response');
    try {
      await applySessionBundle(_storage, outcome, epochAtRequest: epoch);
    } on SessionSupersededException {
      // A newer session won; this answer belongs to a dead one.
      throw const AccountSecurityException('operation_conflict');
    } on SessionPersistenceException {
      throw const AccountSecurityException('session_storage');
    }
    final session = outcome.session;
    return session == null
        ? const BundleResult.reauthenticationRequired()
        : BundleResult.replaced(session);
  }

  @override
  Future<V2OtpChallenge> requestPhoneChange({
    required String newPhone,
    required String locale,
    required ReauthProof proof,
  }) async {
    final response = await _http.post('/auth/phone/change/request', {
      'newPhone': newPhone,
      'locale': locale,
      'reauthProof': proof.peek(ReauthPurpose.phoneChange, _now),
    });
    return _http.challengeFrom(response);
  }

  @override
  Future<SignInMethods> completePhoneChange({
    required String phone,
    required String challengeId,
    required String code,
    required ReauthProof proof,
  }) async {
    final response = await _http.post('/me/sign-in-methods/phone/change', {
      'phone': phone,
      'verificationId': challengeId,
      'code': code,
      'reauthProof': proof.consume(ReauthPurpose.phoneChange, _now),
    });
    try {
      return ApiSignInMethodsRepository.parseBody(response.jsonBody);
    } on SignInMethodsException {
      throw const AccountSecurityException('bad_response');
    }
  }

  @override
  Future<V2OtpChallenge> requestRecoveryCodesRotation({
    required String locale,
    required ReauthProof proof,
  }) async {
    final response = await _http
        .post('/auth/phone/recovery-codes/rotation/request', {
          'locale': locale,
          'passwordReauthProof': proof.peek(
            ReauthPurpose.recoveryCodeEnroll,
            _now,
          ),
        });
    return _http.challengeFrom(response);
  }

  @override
  Future<RecoveryCodesBatch> completeRecoveryCodesRotation({
    required String challengeId,
    required String code,
    required ReauthProof proof,
  }) async {
    final response = await _http
        .post('/auth/phone/recovery-codes/rotation/complete', {
          'challengeId': challengeId,
          'code': code,
          'passwordReauthProof': proof.consume(
            ReauthPurpose.recoveryCodeEnroll,
            _now,
          ),
        });
    final body = response.jsonBody;
    final raw = body?['recoveryCodes'];
    final remaining = body?['remainingCount'];
    if (raw is! List || raw.isEmpty || raw.any((c) => c is! String)) {
      throw const AccountSecurityException('bad_response');
    }
    return RecoveryCodesBatch(
      codes: List<String>.unmodifiable(raw.cast<String>()),
      remainingCount: remaining is int ? remaining : raw.length,
    );
  }
}
