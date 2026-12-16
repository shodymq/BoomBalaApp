import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/secret_screen.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/figma_auth_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';
import 'package:star_kids_mobile/features/onboarding/domain/onboarding_completion.dart';
import 'package:star_kids_mobile/features/onboarding/domain/onboarding_repository.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/controllers/onboarding_controller.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';

import '../helpers/test_app_harness.dart';

const _phone = '+77000000000';
const _password = 'violet comet fern 2048';
const _wrongPassword = 'not the fixture password';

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

class _LocalAuth implements MobileAuthRepository {
  @override
  Future<void> clearSession() async {}

  @override
  Future<Result<void>> logout(MobileAuthSession session) async =>
      const Success(null);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Auth remains in memory in this demo.');
}

class _LocalPhone implements PhonePasswordRepository {
  int attempts = 0;

  @override
  Future<PhoneV2Config> config() async => const PhoneV2Config(
        loginEnabled: true,
        registrationEnabled: false,
        resumeEnabled: false,
        recoveryEnabled: false,
      );

  @override
  Future<MobileAuthSession> login({
    required String phone,
    required String password,
  }) async {
    attempts++;
    if (phone != _phone || password != _password) {
      throw const PhonePasswordException('invalid_credentials');
    }
    return MobileAuthSession(
      user: const MobileAuthUser(id: 'preview-user', phone: _phone),
      phone: _phone,
      accessToken: '',
      refreshToken: '',
      tokenType: 'preview',
      verifiedAt: DateTime.utc(2026, 12, 16),
      authState: const AuthState(
        phoneStatus: PhoneStatus.verified,
        hasPassword: true,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only the in-memory login fixture is enabled.');
}

class _LocalOnboarding implements OnboardingRepository {
  int reads = 0;

  @override
  Future<Result<UserProfile>> fetchProfile() async {
    reads++;
    return const Success(UserProfile(id: 'preview-user', phone: _phone));
  }

  @override
  Future<Result<OnboardingCompletion>> complete({
    required String firstName,
    required List<OnboardingChildDraft> children,
    required String privacyConsentVersion,
    String? childConsentVersion,
  }) async =>
      const Failure('Writing is disabled in the preview.');
}

class _AuthPreview extends StatefulWidget {
  const _AuthPreview({
    required this.phoneRepository,
    required this.onboardingRepository,
  });

  final _LocalPhone phoneRepository;
  final _LocalOnboarding onboardingRepository;

  @override
  State<_AuthPreview> createState() => _AuthPreviewState();
}

class _AuthPreviewState extends State<_AuthPreview> {
  late final _auth = MobileAuthController(
    repository: _LocalAuth(),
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
                  secretScreen: _PreviewSecretScreen(),
                );
              },
            ),
          ),
        )),
      );
}

class _PreviewSecretScreen implements SecretScreen {
  @override
  bool get canShare => false;

  @override
  Future<void> setSecure(bool secure) async {}

  @override
  Future<void> copySensitive(String text) async {}

  @override
  Future<void> share(String text) async {}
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

    final phoneRepository = _LocalPhone();
    final onboardingRepository = _LocalOnboarding();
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
      KzPhoneMaskFormatter.format(_phone.substring(2)),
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
      _wrongPassword,
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Неверный номер или пароль.'), findsOneWidget);
    await _capture(tester, 'wrong-password');

    await tester.enterText(
      find.byKey(const ValueKey('v2-password')),
      _password,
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
