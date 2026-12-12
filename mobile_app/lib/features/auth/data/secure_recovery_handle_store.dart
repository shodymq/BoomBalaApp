import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../debug/secure_storage_diagnostics.dart';

import '../domain/recovery_handle.dart';

/// Keychain/Keystore-backed [RecoveryHandleStore]. Never logs.
class SecureRecoveryHandleStore implements RecoveryHandleStore {
  SecureRecoveryHandleStore({FlutterSecureStorage? storage})
      : _storage = storage ?? platformSecureStorage();

  final FlutterSecureStorage _storage;

  static String keyFor(String userId) => 'recovery_handle_v1_$userId';

  @override
  Future<void> save(String userId, String handle) =>
      _storage.write(key: keyFor(userId), value: handle);

  @override
  Future<String?> read(String userId) => _storage.read(key: keyFor(userId));

  static String unconfirmedKeyFor(String userId) =>
      'recovery_handle_unconfirmed_v1_$userId';

  @override
  Future<void> delete(String userId) async {
    await _storage.delete(key: keyFor(userId));
    await _storage.delete(key: unconfirmedKeyFor(userId));
  }

  @override
  Future<bool> isUnconfirmed(String userId) async =>
      await _storage.read(key: unconfirmedKeyFor(userId)) == '1';

  @override
  Future<void> setUnconfirmed(String userId, bool value) => value
      ? _storage.write(key: unconfirmedKeyFor(userId), value: '1')
      : _storage.delete(key: unconfirmedKeyFor(userId));
}
