import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Device binding for the closed iPhone staging "Войти как тестировщик" button.
///
/// A random 256-bit key is generated once on the device and kept in the
/// Keychain (this device only, readable after the first unlock following a
/// reboot, never synced or backed up to another device). The server knows only
/// its SHA-256 (STAGE_SYNTHETIC_LOGIN_DEVICE_KEY_SHA256); enrolling the device
/// means putting that fingerprint into the staging config once. Clearing or
/// changing the server hash revokes the device. Signing out does not delete
/// the key: it is the device binding, not a session.
class StageTesterDeviceKey {
  StageTesterDeviceKey({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
                synchronizable: false,
              ),
            );

  static const _key = 'bb_stage_tester_device_key_v1';

  final FlutterSecureStorage _storage;
  String? _cached;

  /// The device key, generated and persisted on first use. Throws if the
  /// Keychain cannot confirm the write, so an unsaved key is never used.
  Future<String> readOrCreate() async {
    final cached = _cached;
    if (cached != null) return cached;
    final stored = await _storage.read(key: _key);
    if (stored != null && stored.length >= 43) {
      return _cached = stored;
    }
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final key = base64Url.encode(bytes).replaceAll('=', '');
    await _storage.write(key: _key, value: key);
    if (await _storage.read(key: _key) != key) {
      throw StateError('Keychain did not confirm the device key write.');
    }
    return _cached = key;
  }

  /// Public, non-secret enrollment fingerprint: SHA-256 hex of the key.
  static String fingerprintOf(String key) =>
      sha256.convert(utf8.encode(key)).toString();
}
