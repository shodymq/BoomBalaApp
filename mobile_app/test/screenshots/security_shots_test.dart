// QA evidence for the Security Center family (widget-test render with FAKE
// repositories; never a server, never real OTP). Run with:
//   flutter test test/screenshots/security_shots_test.dart \
//     --dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED=true \
//     --dart-define=SHOT_DIR=<dir> --dart-define=SHOT_TAG=v2
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/account_deletion/domain/account_deletion_repository.dart';
import 'package:star_kids_mobile/features/account_deletion/presentation/account_deletion_page.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/domain/sign_in_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/password_change_page.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/phone_verification_page.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/security_center_page.dart';
import 'package:star_kids_mobile/features/security/presentation/security_deps.dart';

import '../helpers/fake_phone_password.dart';
import '../helpers/fake_security.dart';
import '../helpers/test_app_harness.dart';
import 'shot_support.dart';

class _V {
  const _V(this.name, this.locale, this.dark, this.size, this.scale);
  final String name;
  final Locale locale;
  final bool dark;
  final Size size;
  final double scale;
}

const _variants = [
  _V('ru-light-390', Locale('ru'), false, Size(390, 844), 1.0),
  _V('ru-dark-390', Locale('ru'), true, Size(390, 844), 1.0),
  _V('kk-light-390', Locale('kk'), false, Size(390, 844), 1.0),
  _V('kk-dark-320-x1.5', Locale('kk'), true, Size(320, 640), 1.5),
  _V('ru-light-320', Locale('ru'), false, Size(320, 640), 1.0),
];

class _Methods implements SignInMethodsRepository {
  @override
  Future<SignInMethods> list() async => const SignInMethods(identities: []);
  @override
  Future<SignInMethods> linkClerk(String t) async => list();
  @override
  Future<SignInMethods> unlink(String id, SignInProof p) async => list();
  @override
  Future<SignInMethods> changePhone(
          {required String phone,
          required String verificationId,
          required String code,
          required String freshClerkSessionToken}) =>
      list();
}

class _Del implements AccountDeletionRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}

void main() {
  setUpAll(loadShotFonts);

  Future<void> show(
    WidgetTester tester,
    _V v,
    String name,
    Widget Function(SecurityDeps d, FakeAccountSecurityRepository sec,
            FakePhoneOtpRepository otp)
        build, {
    Map<String, bool> caps = const {
      'changePassword': true,
      'recoveryCodes': true,
      'changePhone': true,
    },
    Future<void> Function(
            FakeAccountSecurityRepository sec, FakePhoneOtpRepository otp)?
        before,
    Future<void> Function()? after,
  }) async {
    tester.view.physicalSize = v.size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue =
        v.dark ? Brightness.dark : Brightness.light;
    tester.platformDispatcher.textScaleFactorTestValue = v.scale;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAllTestValues();
    });
    final sec = FakeAccountSecurityRepository()
      ..snapshot = const AccountSecuritySnapshot(
        hasPassword: true,
        signInMethods: SignInMethods(identities: [
          SignInIdentity(id: 'g1', method: 'google'),
          SignInIdentity(id: 'a1', method: 'apple'),
        ]),
        recoveryCodes: RecoveryCodesInfo(remainingCount: 4),
      );
    final otp = FakePhoneOtpRepository();
    final auth = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: FakePhonePasswordRepository(),
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
    await auth.signInWithPhonePassword(
        phone: '+7 (701) 123-45-67', password: 'correct horse battery');
    auth.applyAuthState(AuthState(
      phoneStatus: PhoneStatus.verified,
      hasPassword: true,
      capabilities: AuthCapabilities(caps),
    ));
    final deps = SecurityDeps(
      security: sec,
      otp: otp,
      auth: auth,
      secretScreen: FakeSecretScreen(),
      config: const PhoneV2Config(
          loginEnabled: true, registrationEnabled: true, resumeEnabled: true),
      consentVersion: 'v1-test',
      now: () => DateTime(2026, 5, 1, 12),
      signInMethods: _Methods(),
      clerkStepUps: [
        ClerkStepUp(label: 'Google', request: (_) async => 'x'),
        ClerkStepUp(label: 'Apple', request: (_) async => 'x'),
      ],
    );
    if (before != null) await before(sec, otp);
    // The boundary wraps the whole app so sheets and dialogs are captured.
    await tester.pumpWidget(RepaintBoundary(
      key: shotKey,
      child: buildTestApp(locale: v.locale, child: build(deps, sec, otp)),
    ));
    await tester.pumpAndSettle();
    if (after != null) await after();
    await shot(tester, '${name}_${v.name}');
  }

  for (final v in _variants) {
    testWidgets('security center ${v.name}', (tester) async {
      await show(tester, v, '10-security-center',
          (d, s, o) => SecurityCenterPage(deps: d));
    });
    testWidgets('devices error ${v.name}', (tester) async {
      await show(tester, v, '11-devices-error',
          (d, s, o) => SecurityCenterPage(deps: d),
          before: (s, o) async =>
              s.sessionsFailure = const AccountSecurityException('network'));
    });
    testWidgets('password change + reauth ${v.name}', (tester) async {
      await show(tester, v, '12-password-change',
          (d, s, o) => PasswordChangePage(deps: d));
    });
    testWidgets('reauth wrong password ${v.name}', (tester) async {
      await show(
        tester,
        v,
        '13-reauth-error',
        (d, s, o) => PasswordChangePage(deps: d),
        before: (s, o) async =>
            s.failWith = const AccountSecurityException('invalid_credentials'),
        after: () async {
          await tester.enterText(
              find.byKey(const ValueKey('pwchange-new')), 'new new new new 1');
          await tester.enterText(find.byKey(const ValueKey('pwchange-repeat')),
              'new new new new 1');
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('pwchange-submit')));
          await tester.pumpAndSettle();
          await tester.enterText(
              find.byKey(const ValueKey('reauth-password')), 'wrong pass 123');
          await tester.tap(find.byKey(const ValueKey('reauth-submit')));
          await tester.pumpAndSettle();
        },
      );
    });
    testWidgets('verification unavailable ${v.name}', (tester) async {
      await show(
        tester,
        v,
        '14-otp-unavailable',
        (d, s, o) => PhoneVerificationPage(deps: d),
        caps: const {'verifyPhone': true},
        before: (s, o) async => o.failWith =
            const AccountSecurityException('capability_unavailable'),
        after: () async {
          await tester.tap(find.byKey(const ValueKey('verify-send')));
          await tester.pumpAndSettle();
        },
      );
    });
    testWidgets('deletion by password ${v.name}', (tester) async {
      await show(
        tester,
        v,
        '15-deletion',
        (d, s, o) => AccountDeletionPage(
          repository: _Del(),
          passwordAvailable: true,
          hasPhoneIdentity: false,
          hasProviderIdentity: false,
          requestPasswordProof: (_) async => throw UnimplementedError(),
        ),
      );
    });
  }
}
