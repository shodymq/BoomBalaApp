import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/onboarding/data/api_onboarding_repository.dart';
import 'package:star_kids_mobile/features/onboarding/domain/onboarding_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';

class _Mem implements FlutterSecureStorage {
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

http.Request? _last;

Future<ApiOnboardingRepository> _repo(http.Response Function() me) async {
  final storage = MobileAuthSessionStorage(
    secureStorage: _Mem(),
    allowMemoryFallback: false,
    platformTimeout: const Duration(milliseconds: 40),
    retryDelays: const [],
  );
  await storage.saveSession(
    MobileAuthSession(
      user: const MobileAuthUser(id: 'u1', phone: '+7'),
      phone: '+7',
      accessToken: 'acc',
      refreshToken: 'ref',
      tokenType: 'bearer',
      accessExpiresAt: DateTime.now().add(const Duration(minutes: 20)),
      verifiedAt: DateTime(2026, 1, 1),
    ),
  );
  final client = ApiClient(
    baseUrl: 'http://x/api',
    httpClient: MockClient((req) async {
      _last = req;
      return me();
    }),
  );
  return ApiOnboardingRepository(
    apiClient: client,
    sessionStorage: storage,
    authRepository:
        ApiMobileAuthRepository(apiClient: client, sessionStorage: storage),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Legacy family contract by default; the adult test overrides it.
    AppEnvironment.familyTestOverride = true;
  });
  tearDown(() => AppEnvironment.familyTestOverride = null);

  // Regression: a 2xx without a real profile was read as "onboarding not
  // completed" and sent a registered user back to onboarding.
  for (final body in ['', '<html>Wi-Fi login</html>', '{}']) {
    test('2xx /me without onboarding state is a failure: "$body"', () async {
      final repo = await _repo(() => http.Response(body, 200));
      expect(await repo.fetchProfile(), isA<Failure<UserProfile>>());
    });
  }

  test('real /me profile still maps', () async {
    final repo = await _repo(
      () => http.Response(
        jsonEncode({'id': 'u1', 'onboardingCompleted': true}),
        200,
      ),
    );
    final result = await repo.fetchProfile();
    expect(result, isA<Success<UserProfile>>());
    expect((result as Success<UserProfile>).data.onboardingCompleted, isTrue);
  });

  Future<Map<String, dynamic>> submit(
    List<OnboardingChildDraft> kids, {
    String? childConsent,
  }) async {
    final repo = await _repo(() => http.Response('{}', 422));
    await repo.complete(
      firstName: 'Айжан',
      children: kids,
      privacyConsentVersion: 'v-approved',
      childConsentVersion: childConsent,
    );
    return jsonDecode(_last!.body) as Map<String, dynamic>;
  }

  final kid = OnboardingChildDraft(
    name: 'Али',
    birthDate: DateTime(2020, 5, 1),
    gender: ChildGender.unspecified,
  );

  test('children are sent with the separate guardian consent and its version',
      () async {
    final body = await submit([kid], childConsent: 'child-v1');
    expect(body['childConsentAccepted'], isTrue);
    expect(body['guardianConfirmed'], isTrue);
    expect(body['childConsentVersion'], 'child-v1');
    expect(body['privacyConsentVersion'], 'v-approved');
    // Gender stays optional and is sent as such.
    expect((body['children'] as List).single['gender'], 'unspecified');
  });

  test('no children: no child consent is sent', () async {
    final body = await submit(const [], childConsent: 'child-v1');
    expect(body.containsKey('childConsentAccepted'), isFalse);
    expect(body.containsKey('childConsentVersion'), isFalse);
  });

  test('adult CT (family off): body is exactly {} - no name, consent or kids',
      () async {
    AppEnvironment.familyTestOverride = false;
    final body = await submit(const [], childConsent: 'child-v1');
    expect(body, isEmpty);
  });
}
