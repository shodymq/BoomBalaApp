import '../../../core/utils/result.dart';
import 'mobile_auth_session.dart';
import 'otp_challenge.dart';

/// A WhatsApp-OTP step failed. [code] is the server's machine code (or a client
/// code such as `network`); the UI localises it, so no user text lives here.
class PhoneAuthException implements Exception {
  const PhoneAuthException(this.code, {this.retryAfterSeconds});

  final String code;
  final int? retryAfterSeconds;

  @override
  String toString() => 'PhoneAuthException($code)';
}

/// Sign-in with a one-time code delivered by WhatsApp (official Meta Cloud API
/// on the server). Optional capability of the auth repository, like dev login.
abstract interface class PhoneSignInRepository {
  Future<OtpChallenge> requestPhoneSignInCode({
    required String phone,
    required String locale,
  });

  Future<Result<MobileAuthSession>> verifyPhoneSignIn({
    required String phone,
    required String verificationId,
    required String code,
  });
}

/// Authenticated phone actions: explicit linking of a verified phone to the
/// current account, and a fresh code for re-authentication (account deletion).
abstract interface class PhoneAccountRepository {
  Future<OtpChallenge> requestLinkCode({
    required String phone,
    required String locale,
  });

  /// Returns the verified phone.
  Future<String> verifyLink({
    required String phone,
    required String verificationId,
    required String code,
  });

  /// Sends a code to the account's own verified phone.
  Future<OtpChallenge> requestReauthCode({required String locale});
}
