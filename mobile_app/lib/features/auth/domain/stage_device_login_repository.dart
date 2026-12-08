import '../../../core/utils/result.dart';
import 'mobile_auth_session.dart';

/// Distinct causes for the closed iPhone staging sign-in. Absent key, a
/// temporarily locked Keychain, an unreachable stand (VPN/network) and a
/// server that rejects the key each need a different action.
enum StageDeviceLoginError {
  keyAbsent,
  keyTemporarilyUnavailable,
  keyUnsupported,
  keyFailed,
  network,
  unavailable,
  rejected,
  rateLimited,
  serverTemporarilyUnavailable,
  invalidChallenge,
  storage,
  unexpected,
}

/// A [Failure] that also says which [StageDeviceLoginError] happened, so
/// existing `Failure.message` handling keeps working.
class StageDeviceLoginFailure<T> extends Failure<T> {
  const StageDeviceLoginFailure(this.error, super.message);

  final StageDeviceLoginError error;
}

/// Closed iPhone staging sign-in with a Secure Enclave key that was
/// registered out of band (its public key is configured on the server by an
/// operator; the app never uploads it). Produces the normal session.
abstract interface class StageDeviceLoginRepository {
  /// Base64url of the uncompressed P-256 public key. With [create] the key is
  /// created first when absent; an existing key is never replaced.
  Future<Result<String>> stageDevicePublicKey({bool create = false});

  /// challenge -> local signature -> exchange -> session stored as usual.
  Future<Result<MobileAuthSession>> loginWithStageDevice();
}
