import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

const _channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

MobileAuthSession _session(String refreshToken) => MobileAuthSession(
      user: const MobileAuthUser(id: 'user-1', phone: '+77770000001'),
      phone: '+77770000001',
      accessToken: 'access-$refreshToken',
      refreshToken: refreshToken,
      tokenType: 'bearer',
      verifiedAt: DateTime(2099, 5, 10),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, String> keychain;
  late Duration firstWriteDelay;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    keychain = {};
    firstWriteDelay = Duration.zero;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (call) async {
        final args = call.arguments as Map<Object?, Object?>?;
        switch (call.method) {
          case 'write':
            if (firstWriteDelay != Duration.zero) {
              final delay = firstWriteDelay;
              firstWriteDelay = Duration.zero;
              // A slow keychain write finishes after a newer one was started, as on a busy device.
              await Future<void>.delayed(delay);
            }
            keychain[args!['key'] as String] = args['value'] as String;
            return null;
          case 'read':
            return keychain[args!['key'] as String];
          case 'delete':
            keychain.remove(args!['key'] as String);
            return null;
        }
        return null;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  test('a slow earlier write cannot land after a newer token pair and overwrite it', () async {
    final storage = MobileAuthSessionStorage();
    firstWriteDelay = const Duration(milliseconds: 300);

    // Two refresh results saved back to back: r2 is the newest token pair.
    await Future.wait([
      storage.saveSession(_session('r1-rotated')),
      storage.saveSession(_session('r2-newest')),
    ]);

    // Let the slow earlier write finish, as it would on a busy device, before the read.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect((await storage.readSession())?.refreshToken, 'r2-newest');
  });

  test('a slow keychain write still persists the session and is not replaced by an in-memory fallback', () async {
    final storage = MobileAuthSessionStorage();
    firstWriteDelay = const Duration(milliseconds: 300);

    await storage.saveSession(_session('r-slow'));

    expect(keychain.values.any((value) => value.contains('r-slow')), isTrue);
    expect((await storage.readSession())?.refreshToken, 'r-slow');
  });
}
