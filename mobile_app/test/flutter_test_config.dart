import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Keychain has no native side under `flutter test`. Session storage waits for every keychain write to finish, so the
/// test binding answers with an in-memory store that behaves like the real keychain.
const _secureStorageChannel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final keychain = <String, String>{};
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    _secureStorageChannel,
    (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      final key = args?['key'] as String?;
      switch (call.method) {
        case 'write':
          keychain[key!] = args!['value'] as String;
          return null;
        case 'read':
          return keychain[key];
        case 'delete':
          keychain.remove(key);
          return null;
      }
      return null;
    },
  );
  await testMain();
}
