import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/data/secure_recovery_handle_store.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';

import '../../../helpers/auth_v2_fixtures.dart';
import '../../../helpers/fake_phone_password.dart';

/// Secure storage whose writes take real (async) time and only become
/// "durable" when they complete: a process kill sees only [durable].
class _SlowSecure implements FlutterSecureStorage {
  final Map<String, String> durable = {};

  @override
  dynamic noSuchMethod(Invocation i) {
    final args = i.namedArguments;
    final key = args[#key] as String;
    switch (i.memberName) {
      case #write:
        final value = args[#value] as String;
        return Future<void>.delayed(
            const Duration(milliseconds: 20), () => durable[key] = value);
      case #read:
        return Future<String?>.delayed(
            const Duration(milliseconds: 5), () => durable[key]);
      case #delete:
        return Future<void>.delayed(
            const Duration(milliseconds: 5), () => durable.remove(key));
    }
    return super.noSuchMethod(i);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'process killed the moment the account-key screen appears: session, '
      'key and "unconfirmed" flag are already durable', () async {
    final secure = _SlowSecure();
    final storage = MobileAuthSessionStorage(secureStorage: secure);
    final api = ApiClient(
      baseUrl: 'http://test.invalid/api/v1/mobile',
      httpClient: MockClient((_) async => http.Response(
            jsonEncode(authV2Fixture('register_201_unverified')),
            201,
            headers: {'content-type': 'application/json'},
          )),
    );
    final controller = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: ApiPhonePasswordRepository(
        apiClient: api,
        sessionStorage: storage,
        now: () => DateTime(2026, 5, 1),
      ),
      recoveryHandleStore: SecureRecoveryHandleStore(storage: secure),
      phonePasswordAllowed: () => true,
    );

    // Snapshot of what a kill would leave behind, taken at the first frame
    // the key screen could be shown.
    Map<String, String>? atKeyScreen;
    controller.addListener(() {
      if (controller.awaitingRecoveryHandleAck && atKeyScreen == null) {
        atKeyScreen = Map<String, String>.from(secure.durable);
      }
    });

    final ok = await controller.registerWithPhonePassword(
      phone: '+77010000081',
      password: 'Correct-horse-9battery',
      consentVersion: 'v1',
    );
    expect(ok, isTrue);
    expect(atKeyScreen, isNotNull);
    final snap = atKeyScreen!;
    expect(snap.containsKey('mobile_auth_session_v2'), isTrue,
        reason: 'session must be durable before the key screen');
    final userId = (jsonDecode(snap['mobile_auth_session_v2']!)
        as Map<String, dynamic>)['user']['id'] as String;
    expect(snap[SecureRecoveryHandleStore.keyFor(userId)], isNotEmpty,
        reason: 'key copy must be durable before the key screen');
    expect(snap[SecureRecoveryHandleStore.unconfirmedKeyFor(userId)], '1',
        reason: 'unconfirmed flag must be durable before the key screen');

    // "Restart": a fresh process sees only the snapshot.
    final reborn = _SlowSecure()..durable.addAll(snap);
    final restored =
        await MobileAuthSessionStorage(secureStorage: reborn).readSession();
    expect(restored?.user?.id, userId);
    expect(
        await SecureRecoveryHandleStore(storage: reborn).isUnconfirmed(userId),
        isTrue);
  });
}
