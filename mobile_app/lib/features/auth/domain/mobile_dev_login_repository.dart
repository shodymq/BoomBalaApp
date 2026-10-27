import '../../../core/utils/result.dart';
import 'mobile_auth_session.dart';

/// Local development sign-in (contract: docs/architecture/DEV_LOGIN_LOCAL_V1.md). It is an ordinary MobileSession, not a
/// second identity. Only a debug development build offers it; the API refuses it outside local development.
abstract interface class MobileDevLoginRepository {
  Future<Result<MobileAuthSession>> signInWithDevCredential({
    required String phone,
    required String verificationId,
    required String credential,
  });
}
