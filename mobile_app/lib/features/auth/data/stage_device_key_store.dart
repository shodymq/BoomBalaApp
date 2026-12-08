import 'package:flutter/services.dart';

/// Why the closed-staging device key could not be used. Each kind needs a
/// different action from the tester, so they are never collapsed into one.
enum StageDeviceKeyFailure {
  /// No key was ever created on this iPhone (or it was removed).
  absent,

  /// The Keychain refused for now (device locked, Keychain busy). Retry later.
  temporarilyUnavailable,

  /// No Secure Enclave / not the iOS Profile-dev build (channel missing).
  unsupported,

  /// The native side refused to sign: the bytes are not a closed-staging
  /// sign-in challenge bound to this key. Never a generic signing oracle.
  rejectedMessage,

  /// Anything else the Keychain or Secure Enclave reported.
  failed,
}

class StageDeviceKeyException implements Exception {
  const StageDeviceKeyException(this.kind, [this.detail]);

  final StageDeviceKeyFailure kind;
  final String? detail;

  @override
  String toString() => 'StageDeviceKeyException($kind)';
}

/// Non-exportable P-256 key in the Secure Enclave. Only the public key
/// (65-byte uncompressed X9.63 point) and signatures ever leave the device.
abstract interface class StageDeviceKeyStore {
  /// The public key, or `null` when no key exists. Throws
  /// [StageDeviceKeyException] for every other failure.
  Future<Uint8List?> publicKey();

  /// Creates the key if absent and returns its public key. Never replaces an
  /// existing key (that would silently invalidate the registration).
  Future<Uint8List> createKey();

  /// DER ECDSA-SHA256 signature over [message]. The native side checks that
  /// [message] is a sign-in challenge for [challengeId] bound to this key.
  Future<Uint8List> sign({
    required String challengeId,
    required Uint8List message,
  });
}

/// Talks to `StageDeviceKeyChannel` in ios/Runner. The channel is compiled
/// only into the iOS Profile-dev configuration; elsewhere every call fails
/// with [StageDeviceKeyFailure.unsupported].
class MethodChannelStageDeviceKeyStore implements StageDeviceKeyStore {
  const MethodChannelStageDeviceKeyStore({
    MethodChannel channel = const MethodChannel(channelName),
  }) : _channel = channel;

  static const channelName = 'kz.boombala/stage_device_key';

  final MethodChannel _channel;

  @override
  Future<Uint8List?> publicKey() async {
    final value = await _invoke('publicKey');
    if (value == null) return null;
    return _bytes(value);
  }

  @override
  Future<Uint8List> createKey() async => _bytes(await _invoke('createKey'));

  @override
  Future<Uint8List> sign({
    required String challengeId,
    required Uint8List message,
  }) async {
    return _bytes(
      await _invoke('sign', {'challengeId': challengeId, 'message': message}),
    );
  }

  Future<Object?> _invoke(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      throw const StageDeviceKeyException(StageDeviceKeyFailure.unsupported);
    } on PlatformException catch (error) {
      throw StageDeviceKeyException(_kind(error.code), error.message);
    }
  }

  static StageDeviceKeyFailure _kind(String code) => switch (code) {
        'absent' => StageDeviceKeyFailure.absent,
        'temporary' => StageDeviceKeyFailure.temporarilyUnavailable,
        'unsupported' => StageDeviceKeyFailure.unsupported,
        'rejected_message' => StageDeviceKeyFailure.rejectedMessage,
        _ => StageDeviceKeyFailure.failed,
      };

  static Uint8List _bytes(Object? value) {
    if (value is Uint8List) return value;
    throw const StageDeviceKeyException(StageDeviceKeyFailure.failed);
  }
}
