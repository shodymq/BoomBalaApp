import '../../../core/utils/result.dart';
import 'mobile_auth_session.dart';

/// Local-development login. It exchanges a one-time credential printed by
/// `backend/scripts/issue_dev_login.py` for the normal `MobileSession`.
///
/// Kept separate from `MobileAuthRepository` so production code paths and
/// existing fakes are untouched. See docs/architecture/DEV_LOGIN_LOCAL_V1.md.
abstract interface class DevLoginRepository {
  Future<Result<MobileAuthSession>> devLogin({
    required String phone,
    required String verificationId,
    required String credential,
  });

  /// Closed iPhone staging: sign in the enrolled device with its Keychain key
  /// (see StageTesterDeviceKey). Same standard session as every other login.
  Future<Result<MobileAuthSession>> testerLogin();
}
