import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/figma_auth_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/controllers/onboarding_controller.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/pages/onboarding_page.dart';

import '../helpers/test_app_harness.dart';
import 'local_auth_fixture.dart';

class _NetworkGuard extends HttpOverrides {
  static int blockedRequests = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _BlockedHttpClient();
}

class _BlockedHttpClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    _NetworkGuard.blockedRequests++;
    throw StateError('Network access is disabled in this preview test.');
  }
}

class _AuthPreview extends StatefulWidget {
  const _AuthPreview({
    required this.phoneRepository,
    required this.onboardingRepository,
  });

  final LocalPhoneRepository phoneRepository;
  final LocalOnboardingRepository onboardingRepository;

  @override
  State<_AuthPreview> createState() => _AuthPreviewState();
}

class _AuthPreviewState extends State<_AuthPreview> {
  late final _auth = MobileAuthController(
    repository: LocalAuthRepository(),
    phonePasswordRepository: widget.phoneRepository,
    phonePasswordAllowed: () => true,
  );
  late final _onboarding = OnboardingController(
    authController: _auth,
    repository: widget.onboardingRepository,
  );

  @override
  void dispose() {
    _onboarding.dispose();
    _auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FigmaAuthMethods(
        phone: () => Navigator.of(context).push<void>(MaterialPageRoute(
          builder: (_) => RepaintBoundary(
            key: const ValueKey('auth-preview-capture'),
            child: AnimatedBuilder(
              animation: Listenable.merge([_auth, _onboarding]),
              builder: (context, _) {
                if (_auth.isAuthenticated) {
                  if (_onboarding.status == OnboardingStatus.required) {
                    return OnboardingPage(
                      controller: _onboarding,
                      onSignOut: _auth.logout,
                    );
                  }
                  return const Scaffold(
                    body: Center(child: Text('Загружаем локальный профиль…')),
                  );
                }
                return PhonePasswordFlowPage(
                  controller: _auth,
                  consentVersion: 'local-preview',
                  secretScreen: LocalSecretScreen(),
                );
              },
            ),
          ),
        )),
      );
}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('auth-preview-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(const String.fromEnvironment(
      'EVIDENCE_DIR',
      defaultValue: '../evidence/local-auth-preview',
    ));
    await directory.create(recursive: true);
    await File('${directory.path}/$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    HttpOverrides.global = _NetworkGuard();
    for (final pair in [
      ('AuthRubik', 'Rubik.ttf'),
      ('AuthNunitoVariable', 'Nunito-Variable.ttf'),
    ]) {
      final loader = FontLoader(pair.$1)
        ..addFont(rootBundle.load('assets/figma_auth/fonts/${pair.$2}'));
      await loader.load();
    }
  });

  testWidgets('local fake credentials exercise failure and real login route',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAllTestValues();
    });

    final phoneRepository = LocalPhoneRepository();
    final onboardingRepository = LocalOnboardingRepository();
    await tester.pumpWidget(buildTestApp(
      child: _AuthPreview(
        phoneRepository: phoneRepository,
        onboardingRepository: onboardingRepository,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Войти по телефону'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('v2-phone')),
      KzPhoneMaskFormatter.format(previewPhone.substring(2)),
    );
    await tester.pump();
    expect(
      tester
          .widget<InkWell>(
            find.byKey(const ValueKey('v2-phone-continue')),
          )
          .onTap,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('v2-signin-submit')), findsOneWidget);
    expect(find.text('Вход по номеру'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('v2-password')),
      previewWrongPassword,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Неверный номер или пароль.'), findsOneWidget);
    await _capture(tester, 'wrong-password');

    await tester.enterText(
      find.byKey(const ValueKey('v2-password')),
      previewPassword,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.textContaining('Добро пожаловать'), findsOneWidget);
    expect(phoneRepository.attempts, 2);
    expect(onboardingRepository.reads, 1);
    expect(_NetworkGuard.blockedRequests, 0);
    await _capture(tester, 'successful-login-next-screen');
    expect(tester.takeException(), isNull);
  });
}
