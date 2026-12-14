import '../../../core/api/api_client.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/otp_challenge.dart';
import '../domain/phone_auth.dart';
import 'mobile_auth_authorization.dart';
import 'mobile_auth_session_storage.dart';
import 'phone_auth_api.dart';

class ApiPhoneAccountRepository implements PhoneAccountRepository {
  ApiPhoneAccountRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
  })  : _apiClient = apiClient,
        _sessionStorage = sessionStorage;

  final ApiClient _apiClient;
  final MobileAuthSessionStorage _sessionStorage;

  Future<Map<String, String>> _headers() async {
    final MobileAuthSession? session = await _sessionStorage.readFreshSession();
    if (session == null) throw const PhoneAuthException('not_signed_in');
    return buildMobileAuthAuthorizationHeader(session);
  }

  @override
  Future<OtpChallenge> requestLinkCode({
    required String phone,
    required String locale,
  }) async {
    final response = await phonePost(
        _apiClient,
        '/link/request',
        {
          'phone': phone,
          'locale': locale,
        },
        headers: await _headers());
    if (!response.isSuccess) throw phoneFailure(response);
    return challengeFrom(response, phone: phone);
  }

  @override
  Future<String> verifyLink({
    required String phone,
    required String verificationId,
    required String code,
  }) async {
    final response = await phonePost(
        _apiClient,
        '/link/verify',
        {
          'phone': phone,
          'verificationId': verificationId,
          'code': code,
        },
        headers: await _headers());
    if (!response.isSuccess) throw phoneFailure(response);
    return (response.jsonBody?['phone'] as String?) ?? phone;
  }

  @override
  Future<OtpChallenge> requestReauthCode({required String locale}) async {
    final response = await phonePost(
        _apiClient,
        '/reauth/request',
        {
          'locale': locale,
        },
        headers: await _headers());
    if (!response.isSuccess) throw phoneFailure(response);
    return challengeFrom(response, phone: '');
  }
}
