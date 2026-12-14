import '../../../core/api/api_client.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/sign_in_methods.dart';
import 'mobile_auth_authorization.dart';
import 'mobile_auth_session_storage.dart';

class ApiSignInMethodsRepository implements SignInMethodsRepository {
  ApiSignInMethodsRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
  }) : _apiClient = apiClient,
       _sessionStorage = sessionStorage;

  static const _base = '/me/sign-in-methods';

  final ApiClient _apiClient;
  final MobileAuthSessionStorage _sessionStorage;

  Future<Map<String, String>> _headers() async {
    final MobileAuthSession? session = await _sessionStorage.readFreshSession();
    if (session == null) throw const SignInMethodsException('not_signed_in');
    return buildMobileAuthAuthorizationHeader(session);
  }

  @override
  Future<SignInMethods> list() async {
    final headers = await _headers();
    return _parse(
      await _call(() => _apiClient.getJson(_base, headers: headers)),
    );
  }

  @override
  Future<SignInMethods> linkClerk(String freshClerkSessionToken) async {
    final headers = await _headers();
    return _parse(
      await _call(
        () => _apiClient.postJson(
          '$_base/clerk',
          body: {'clerkSessionToken': freshClerkSessionToken},
          headers: headers,
        ),
      ),
    );
  }

  @override
  Future<SignInMethods> unlink(String identityId, SignInProof proof) async {
    final headers = await _headers();
    return _parse(
      await _call(
        () => _apiClient.postJson(
          '$_base/${Uri.encodeComponent(identityId)}/unlink',
          body: proof.toJson(),
          headers: headers,
        ),
      ),
    );
  }

  @override
  Future<SignInMethods> changePhone({
    required String phone,
    required String verificationId,
    required String code,
    required String freshClerkSessionToken,
  }) async {
    final headers = await _headers();
    return _parse(
      await _call(
        () => _apiClient.postJson(
          '$_base/phone/change',
          body: {
            'phone': phone,
            'verificationId': verificationId,
            'code': code,
            'clerkSessionToken': freshClerkSessionToken,
          },
          headers: headers,
        ),
      ),
    );
  }

  Future<ApiClientResponse> _call(
    Future<ApiClientResponse> Function() send,
  ) async {
    final ApiClientResponse response;
    try {
      response = await send();
    } catch (_) {
      throw const SignInMethodsException('network');
    }
    if (!response.isSuccess) {
      final error = response.jsonBody?['error'];
      final code = error is Map<String, dynamic>
          ? error['code'] as String?
          : null;
      throw SignInMethodsException(code ?? 'unknown_${response.statusCode}');
    }
    return response;
  }

  static SignInMethods _parse(ApiClientResponse response) =>
      parseBody(response.jsonBody);

  /// Parses the existing sign-in-methods DTO (also embedded in `/me/security`).
  static SignInMethods parseBody(Map<String, dynamic>? body) {
    final raw = body?['identities'];
    if (raw is! List) throw const SignInMethodsException('bad_response');
    final identities = <SignInIdentity>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final id = item['id'];
      final method = item['method'];
      if (id is! String || method is! String) continue;
      final created = item['createdAt'];
      identities.add(
        SignInIdentity(
          id: id,
          method: method,
          createdAt: created is String ? DateTime.tryParse(created) : null,
        ),
      );
    }
    final phone = body?['phone'];
    return SignInMethods(
      identities: identities,
      phone: phone is String ? phone : null,
      phoneSignIn: body?['phoneSignIn'] == true,
    );
  }
}
