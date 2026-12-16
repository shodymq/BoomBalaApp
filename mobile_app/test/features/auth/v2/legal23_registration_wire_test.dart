import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';

import '../../../helpers/auth_v2_fixtures.dart';
import '../../../helpers/fake_phone_password.dart';
import '../../../helpers/test_app_harness.dart';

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

/// Drives the real page -> real controller -> real HTTP repository and
/// records the exact bytes of the `/register` request. When
/// `LEGAL23_WIRE_OUT` is set the captured requests are written there so the
/// backend candidate's own validator can be run against them (see
/// docs/release/LEGAL23_REGISTRATION_WIRE_CHECK.md).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const password = 'blue lemon river sky';
  final captured = <Map<String, dynamic>>[];

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDownAll(() {
    final out = Platform.environment['LEGAL23_WIRE_OUT'];
    if (out != null && out.isNotEmpty) {
      File(out).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(captured),
      );
    }
  });

  final allRequests = <http.Request>[];

  Future<List<http.Request>> run(
    WidgetTester tester, {
    required Locale locale,
    required String scenario,
    bool absent = true,
    http.Response? firstRegister,
  }) async {
    final requests = allRequests..clear();
    var registers = 0;
    final api = ApiClient(
      baseUrl: 'http://test.invalid/api/v1/mobile',
      httpClient: MockClient((req) async {
        requests.add(req);
        if (req.url.path.endsWith('/phone/config')) {
          return http.Response(jsonEncode(authV2Fixture('config_all_on')), 200,
              headers: {'content-type': 'application/json'});
        }
        if (req.url.path.endsWith('/register')) {
          registers++;
          if (registers == 1 && firstRegister != null) return firstRegister;
          return http.Response(
              jsonEncode(authV2Fixture('register_201_unverified')), 201,
              headers: {'content-type': 'application/json'});
        }
        return http.Response('{}', 404);
      }),
    );
    final controller = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: ApiPhonePasswordRepository(
        apiClient: api,
        sessionStorage: MobileAuthSessionStorage(secureStorage: _Mem()),
        now: () => DateTime(2026, 12, 16),
      ),
      phonePasswordAllowed: () => true,
    );
    await controller.loadPhoneV2Config();
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(buildTestApp(
      locale: locale,
      child: PhonePasswordFlowPage(
        controller: controller,
        consentVersion: 'consentA-2.3',
        secretScreen: FakeSecretScreen(),
        initialStep: PhoneV2Step.create,
        initialPhone: '+77050000001',
      ),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('v2-password')), password);
    await tester.enterText(
        find.byKey(const ValueKey('v2-last-name')), 'Пример');
    await tester.enterText(
        find.byKey(const ValueKey('v2-first-name')), 'Синтетик');
    if (absent) {
      await tester
          .ensureVisible(find.byKey(const ValueKey('v2-patronymic-absent')));
      await tester.tap(find.byKey(const ValueKey('v2-patronymic-absent')));
    } else {
      await tester.enterText(
          find.byKey(const ValueKey('v2-patronymic')), 'Тестовна');
    }
    for (final k in ['v2-adult', 'v2-consent', 'v2-terms']) {
      await tester.ensureVisible(find.byKey(ValueKey(k)));
      await tester.tap(find.byKey(ValueKey(k)));
      await tester.pump();
    }
    await tester.ensureVisible(find.byKey(const ValueKey('v2-create-submit')));
    await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
    await tester.pumpAndSettle();
    final regs =
        requests.where((r) => r.url.path.endsWith('/register')).toList();
    for (final r in regs) {
      captured.add({
        'scenario': scenario,
        'method': r.method,
        'path': r.url.path,
        'body': jsonDecode(r.body),
      });
    }
    return regs;
  }

  setUp(() => AppEnvironment.termsVersionTestOverride = 'terms-2.3');
  tearDown(() => AppEnvironment.termsVersionTestOverride = null);

  testWidgets('RU, no patronymic: exact strict body on POST /register',
      (tester) async {
    final regs =
        await run(tester, locale: const Locale('ru'), scenario: 'ru_absent');
    expect(regs, hasLength(1));
    expect(regs.single.method, 'POST');
    expect(regs.single.url.path, '/api/v1/mobile/auth/phone/password/register');
    expect(jsonDecode(regs.single.body), {
      'phone': '+77050000001',
      'password': password,
      'consentVersion': 'consentA-2.3',
      'givenName': 'Синтетик',
      'familyName': 'Пример',
      'patronymic': null,
      'patronymicAbsent': true,
      'adultConfirmed': true,
      'consentAccepted': true,
      'termsAccepted': true,
      'consentLocale': 'ru',
      'termsVersion': 'terms-2.3',
    });
    expect(allRequests.where((r) => r.url.path.contains('/profile')), isEmpty,
        reason: 'no profile write; the register request carries the names');
  });

  testWidgets('KK, with patronymic', (tester) async {
    final regs = await run(tester,
        locale: const Locale('kk'), scenario: 'kk_patronymic', absent: false);
    final body = jsonDecode(regs.single.body) as Map<String, dynamic>;
    expect(body['patronymic'], 'Тестовна');
    expect(body['patronymicAbsent'], false);
    expect(body['consentLocale'], 'kk');
  });

  testWidgets('409 consent_outdated: boxes cleared, config refreshed',
      (tester) async {
    final regs = await run(
      tester,
      locale: const Locale('ru'),
      scenario: 'consent_outdated',
      firstRegister: http.Response(
        jsonEncode({
          'error': {
            'code': 'consent_outdated',
            'message': 'Read and accept the current documents.',
            'details': [],
          },
        }),
        409,
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(regs, hasLength(1));
    expect(find.byKey(const ValueKey('v2-documents-outdated')), findsOneWidget);
    expect(
        tester.widget<Checkbox>(find.byKey(const ValueKey('v2-consent'))).value,
        isFalse);
    expect(
        tester.widget<Checkbox>(find.byKey(const ValueKey('v2-terms'))).value,
        isFalse);
  });
}
