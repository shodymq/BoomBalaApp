import '../../../core/api/api_client.dart';
import '../domain/otp_challenge.dart';
import '../domain/phone_auth.dart';

/// Shared request/response handling for the /auth/phone endpoints.
Future<ApiClientResponse> phonePost(
  ApiClient client,
  String path,
  Map<String, dynamic> body, {
  Map<String, String>? headers,
}) async {
  try {
    return await client.postJson(
      '/auth/phone$path',
      body: body,
      headers: headers,
    );
  } catch (_) {
    throw const PhoneAuthException('network');
  }
}

PhoneAuthException phoneFailure(ApiClientResponse response) {
  final error = response.jsonBody?['error'];
  final code = error is Map<String, dynamic> ? error['code'] as String? : null;
  return PhoneAuthException(code ?? 'unknown_${response.statusCode}');
}

OtpChallenge challengeFrom(
  ApiClientResponse response, {
  required String phone,
}) {
  final body = response.jsonBody;
  final id = body?['verificationId'];
  final expires = body?['expiresInSeconds'];
  final resend = body?['resendAfterSeconds'];
  if (id is! String || expires is! int) {
    throw const PhoneAuthException('bad_response');
  }
  return OtpChallenge(
    phone: phone,
    verificationId: id,
    expiresIn: Duration(seconds: expires),
    requestedAt: DateTime.now(),
    resendAfter: Duration(seconds: resend is int ? resend : 60),
  );
}
