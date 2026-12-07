import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';

class _Secure implements FlutterSecureStorage {
  final data = <String, String>{};
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    if (i.memberName == #write) {
      data[a[#key] as String] = a[#value] as String;
      return Future<void>.value();
    }
    if (i.memberName == #read) {
      return Future<String?>.value(data[a[#key] as String]);
    }
    if (i.memberName == #delete) {
      data.remove(a[#key] as String);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

http.Response _j(int c, Object b) => http.Response(jsonEncode(b), c,
    headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'reactive 401: a revoked refresh token seen by a feature repository '
      'signs the UI out', () async {
    var revoked = false;
    final storage = MobileAuthSessionStorage(
      secureStorage: _Secure(),
      allowMemoryFallback: false,
    );
    final repo = ApiMobileAuthRepository(
      apiClient: ApiClient(
        baseUrl: 'http://x/api',
        httpClient: MockClient((r) async {
          if (r.url.path.endsWith('/auth/current-user')) {
            return revoked
                ? _j(401, {})
                : _j(200, {'id': 'u1', 'phone': '+7000'});
          }
          if (r.url.path.endsWith('/auth/refresh')) return _j(401, {});
          return http.Response('', 404);
        }),
      ),
      sessionStorage: storage,
    );
    final controller = MobileAuthController(repository: repo);
    repo.onSessionRevoked = controller.onSessionRevoked;

    await storage.saveSession(MobileAuthSession(
      user: const MobileAuthUser(id: 'u1', phone: '+7000'),
      phone: '+7000',
      accessToken: 'acc',
      refreshToken: 'ref',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    ));
    await controller.bootstrap();
    // Let the background current-user sync settle on the valid session.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(controller.isAuthenticated, isTrue);

    // The server revokes the session. A feature repository (profile,
    // children, onboarding, request history, customer QR) gets 401 and calls
    // syncSession, which clears storage.
    revoked = true;
    final stored = await storage.readSession();
    final result = await repo.syncSession(stored!);
    expect(result, isA<Success<MobileAuthSession?>>());
    expect((result as Success<MobileAuthSession?>).data, isNull);
    expect(await storage.readSession(), isNull);

    expect(controller.isAuthenticated, isFalse,
        reason: 'storage is empty but the UI still shows a signed-in shell');
    expect(controller.status, MobileAuthStatus.unauthenticated);
  });
}
