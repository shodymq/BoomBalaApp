import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/recovery_handle.dart';

/// Keychain/Keystore-backed [RecoveryHandleStore]. Never logs.
class SecureRecoveryHandleStore implements RecoveryHandleStore {
  SecureRecoveryHandleStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  static String keyFor(String userId) => 'recovery_handle_v1_$userId';

  @override
  Future<void> save(String userId, String handle) =>
      _storage.write(key: keyFor(userId), value: handle);

  @override
  Future<String?> read(String userId) => _storage.read(key: keyFor(userId));

  @override
  Future<void> delete(String userId) => _storage.delete(key: keyFor(userId));
}
