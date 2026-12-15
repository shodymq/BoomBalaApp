import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/design_system/widgets/primary_button.dart';
import 'package:star_kids_mobile/features/account_deletion/domain/account_deletion_repository.dart';
import 'package:star_kids_mobile/features/account_deletion/presentation/account_deletion_page.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';
import 'package:star_kids_mobile/features/auth/domain/sign_in_methods.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/password_change_page.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/password_recovery_page.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/phone_verification_page.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/recovery_codes_page.dart';
import 'package:star_kids_mobile/features/security/presentation/pages/security_center_page.dart';
import 'package:star_kids_mobile/features/security/presentation/security_deps.dart';
import 'package:star_kids_mobile/features/security/presentation/widgets/password_reauth_sheet.dart';
import 'package:star_kids_mobile/features/security/presentation/widgets/security_center_entry.dart';

import '../../helpers/fake_phone_password.dart';
import '../../helpers/fake_security.dart';
import '../../helpers/test_app_harness.dart';

class _FakeMethods implements SignInMethodsRepository {
  final log = <String>[];
  String? failWith;
  @override
  Future<SignInMethods> list() async => const SignInMethods(identities: []);
  @override
  Future<SignInMethods> linkClerk(String t) async {
    log.add('link:$t');
    if (failWith != null) throw SignInMethodsException(failWith!);
    return const SignInMethods(identities: []);
  }

  @override
  Future<SignInMethods> unlink(String id, SignInProof proof) async {
    log.add('unlink:$id:${proof.clerkSessionToken}');
    if (failWith != null) throw SignInMethodsException(failWith!);
    return const SignInMethods(identities: []);
  }

  @override
  Future<SignInMethods> changePhone({
    required String phone,
    required String verificationId,
    required String code,
    required String freshClerkSessionToken,
  }) async =>
      const SignInMethods(identities: []);
}

class _Env {
  final security = FakeAccountSecurityRepository();
  final otp = FakePhoneOtpRepository();
  final phoneRepo = FakePhonePasswordRepository();
  final secret = FakeSecretScreen();
  late final MobileAuthController auth;
  PhoneV2Config config = const PhoneV2Config(
    loginEnabled: true,
    registrationEnabled: true,
    resumeEnabled: true,
    recoveryEnabled: false,
    verificationEnabled: false,
    passwordReauthEnabled: true,
  );

  Future<void> signIn({
    PhoneStatus status = PhoneStatus.verified,
    Map<String, bool> capabilities = const {},
    bool revokeOthersCapability = true,
    bool hasPassword = true,
  }) async {
    auth = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: phoneRepo,
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
    await auth.signInWithPhonePassword(
        phone: '+7 (701) 123-45-67', password: 'correct horse battery');
    auth.applyAuthState(AuthState(
      phoneStatus: status,
      hasPassword: hasPassword,
      capabilities: AuthCapabilities({
        if (revokeOthersCapability) 'revokeOtherSessions': true,
        ...capabilities,
      }),
    ));
  }

  final methods = _FakeMethods();

  SecurityDeps deps({bool withMethods = true}) => SecurityDeps(
        signInMethods: withMethods ? methods : null,
        security: security,
        otp: otp,
        auth: auth,
        secretScreen: secret,
        config: config,
        consentVersion: 'v1-test',
        now: () => DateTime(2026, 5, 1, 12),
        clerkStepUps: [
          ClerkStepUp(label: 'Google', request: (_) async => 'clerk-fresh'),
        ],
      );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Locale locale = const Locale('ru'),
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearAllTestValues();
  });
  await tester.pumpWidget(buildTestApp(locale: locale, child: child));
  await tester.pump();
  await tester.pump();
}

Finder _k(String key) => find.byKey(ValueKey(key));

/// At 320dp / 1.5x the page is a lazy list: bring a not-yet-built child on screen.
Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 120,
      scrollable: find.byType(Scrollable).first, maxScrolls: 60);
  await tester.pump();
}

void main() {
  group('PasswordReauthSheet', () {
    Future<void> open(WidgetTester tester, _Env env,
        {ReauthPurpose purpose = ReauthPurpose.accountDeletion,
        Locale locale = const Locale('ru'),
        Size size = const Size(390, 844),
        double scale = 1.0,
        Brightness brightness = Brightness.light,
        void Function(ReauthProof?)? onResult}) async {
      await _pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('open'),
                onPressed: () async {
                  final p = await showPasswordReauthSheet(context,
                      repository: env.security, purpose: purpose);
                  onResult?.call(p);
                },
                child: const Text('go'),
              ),
            ),
          ),
        ),
        locale: locale,
        size: size,
        textScale: scale,
        brightness: brightness,
      );
      await tester.tap(_k('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('returns a one-time proof; password is obscured by default',
        (tester) async {
      final env = _Env();
      ReauthProof? got;
      await open(tester, env, onResult: (p) => got = p);
      final field = tester.widget<EditableText>(find.descendant(
          of: _k('reauth-password'), matching: find.byType(EditableText)));
      expect(field.obscureText, isTrue);
      await tester.tap(_k('reauth-toggle'));
      await tester.pump();
      expect(
          tester
              .widget<EditableText>(find.descendant(
                  of: _k('reauth-password'),
                  matching: find.byType(EditableText)))
              .obscureText,
          isFalse);
      await tester.enterText(_k('reauth-password'), 'my password 123');
      await tester.tap(_k('reauth-submit'));
      await tester.pumpAndSettle();
      expect(got!.purpose, ReauthPurpose.accountDeletion);
      expect(env.security.log, ['reauth:account_deletion']);
    });

    testWidgets('cancel returns null and sends nothing', (tester) async {
      final env = _Env();
      var called = false;
      ReauthProof? got;
      await open(tester, env, onResult: (p) {
        called = true;
        got = p;
      });
      await tester.tap(_k('reauth-cancel'));
      await tester.pumpAndSettle();
      expect(called, isTrue);
      expect(got, isNull);
      expect(env.security.log, isEmpty);
    });

    testWidgets('wrong password: neutral text, sheet stays', (tester) async {
      final env = _Env();
      env.security.failWith =
          const AccountSecurityException('invalid_credentials');
      await open(tester, env);
      await tester.enterText(_k('reauth-password'), 'nope');
      await tester.tap(_k('reauth-submit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Пароль не подошёл'), findsOneWidget);
      expect(_k('reauth-submit'), findsOneWidget);
    });

    testWidgets('rate limit shows the server seconds and disables submit',
        (tester) async {
      final env = _Env();
      env.security.failWith =
          const AccountSecurityException('rate_limited', retryAfterSeconds: 40);
      await open(tester, env);
      await tester.enterText(_k('reauth-password'), 'x');
      await tester.tap(_k('reauth-submit'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('сек'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 45));
    });

    for (final locale in const [Locale('ru'), Locale('kk')]) {
      for (final dark in [false, true]) {
        testWidgets(
            '320dp / 1.5x text / ${locale.languageCode} / ${dark ? 'dark' : 'light'}: no overflow',
            (tester) async {
          final env = _Env();
          env.security.failWith =
              const AccountSecurityException('invalid_credentials');
          await open(tester, env,
              locale: locale,
              size: const Size(320, 640),
              scale: 1.5,
              brightness: dark ? Brightness.dark : Brightness.light);
          await tester.enterText(_k('reauth-password'), 'x');
          await tester.tap(_k('reauth-submit'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('Security Center capability matrix', () {
    testWidgets('everything OFF = devices, sign-out, deletion only',
        (tester) async {
      final env = _Env();
      await env.signIn(status: PhoneStatus.unverified, hasPassword: false);
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      for (final key in [
        'sec-verify-phone',
        'sec-change-phone',
        'sec-change-password',
        'sec-recovery-codes',
      ]) {
        expect(_k(key), findsNothing, reason: key);
      }
      expect(_k('sec-reissue-key'), findsNothing);
      expect(_k('sec-session-s-current'), findsOneWidget);
      expect(_k('sec-logout'), findsOneWidget);
      expect(_k('sec-delete'), findsOneWidget);
    });

    testWidgets('unverified phone: calm text, verify only when enabled',
        (tester) async {
      final env = _Env();
      env.config =
          const PhoneV2Config(loginEnabled: true, verificationEnabled: true);
      await env.signIn(
          status: PhoneStatus.unverified, capabilities: {'verifyPhone': true});
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(_k('sec-verify-phone'), findsOneWidget);
      expect(find.textContaining('не мешает'), findsOneWidget);
      // server says yes but config says no: hidden
      await tester.pumpWidget(const SizedBox());
      final env2 = _Env();
      await env2.signIn(
          status: PhoneStatus.unverified, capabilities: {'verifyPhone': true});
      await _pump(tester, SecurityCenterPage(deps: env2.deps()));
      await tester.pumpAndSettle();
      expect(_k('sec-verify-phone'), findsNothing);
    });

    testWidgets('verified + changePhone / changePassword / recoveryCodes',
        (tester) async {
      final env = _Env();
      await env.signIn(capabilities: {
        'changePhone': true,
        'changePassword': true,
        'recoveryCodes': true,
        'rotateAccountKey': true,
      });
      await _pump(tester, SecurityCenterPage(deps: env.deps()),
          size: const Size(390, 1400));
      await tester.pumpAndSettle();
      expect(_k('sec-change-phone'), findsOneWidget);
      expect(_k('sec-change-password'), findsOneWidget);
      expect(_k('sec-recovery-codes'), findsOneWidget);
      expect(_k('sec-reissue-key'), findsOneWidget);
      expect(find.textContaining('Осталось кодов: 2'), findsOneWidget);
    });

    testWidgets('account key text is honest about lost keys', (tester) async {
      final env = _Env();
      await env.signIn(capabilities: {'rotateAccountKey': true});
      await _pump(tester, SecurityCenterPage(deps: env.deps()),
          size: const Size(390, 1400));
      await tester.pumpAndSettle();
      expect(find.textContaining('автоматически вернуть доступ нельзя'),
          findsOneWidget);
    });

    testWidgets('sessions: empty, error+retry and no technical fields',
        (tester) async {
      final env = _Env();
      await env.signIn();
      env.security.sessions = const [];
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(find.text('Нет активных входов.'), findsOneWidget);

      await tester.pumpWidget(const SizedBox()); // fresh State for env2
      final env2 = _Env();
      await env2.signIn();
      env2.security.sessionsFailure = const AccountSecurityException('network');
      await _pump(tester, SecurityCenterPage(deps: env2.deps()));
      await tester.pumpAndSettle();
      expect(_k('sec-sessions-retry'), findsOneWidget);
      env2.security.sessionsFailure = null;
      await tester.tap(_k('sec-sessions-retry'));
      await tester.pumpAndSettle();
      expect(_k('sec-session-s-current'), findsOneWidget);
      expect(find.textContaining('s-current'), findsNothing,
          reason: 'raw ids are never shown');
    });

    testWidgets('revoking another device asks for confirmation first',
        (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(tester, SecurityCenterPage(deps: env.deps()),
          size: const Size(390, 1400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(_k('sec-session-revoke-s-other'));
      await tester.tap(_k('sec-session-revoke-s-other'));
      await tester.pumpAndSettle();
      expect(env.security.log.where((l) => l.startsWith('revoke:')), isEmpty);
      await tester.tap(_k('confirm-cancel'));
      await tester.pumpAndSettle();
      expect(env.security.log.where((l) => l.startsWith('revoke:')), isEmpty);
      await tester.tap(_k('sec-session-revoke-s-other'));
      await tester.pumpAndSettle();
      await tester.tap(_k('confirm-ok'));
      await tester.pumpAndSettle();
      expect(env.security.log, contains('revoke:s-other'));
      expect(_k('sec-session-s-other'), findsNothing);
    });

    testWidgets('revoke-others and key reissue stay hidden without capability',
        (tester) async {
      final env = _Env();
      await env.signIn(
        capabilities: {'recoveryCodes': true},
        revokeOthersCapability: false,
      );
      await _pump(tester, SecurityCenterPage(deps: env.deps()),
          size: const Size(390, 1400));
      await tester.pumpAndSettle();
      expect(_k('sec-revoke-others'), findsNothing);
      expect(_k('sec-reissue-key'), findsNothing);
    });

    testWidgets('revoke-others with a password uses a session_revoke proof',
        (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(tester, SecurityCenterPage(deps: env.deps()),
          size: const Size(390, 1400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(_k('sec-revoke-others'));
      await tester.tap(_k('sec-revoke-others'));
      await tester.pumpAndSettle();
      await tester.tap(_k('confirm-ok'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('reauth-password'), 'a password 1234');
      await tester.tap(_k('reauth-submit'));
      await tester.pumpAndSettle();
      expect(env.security.log, contains('reauth:session_revoke'));
      expect(env.security.log, contains('revoke-others:proof'));
    });

    testWidgets(
        'revoke-others for a passwordless account uses the Clerk step-up',
        (tester) async {
      final env = _Env();
      await env.signIn(hasPassword: false);
      env.security.snapshot = const AccountSecuritySnapshot(
          hasPassword: false, signInMethods: SignInMethods(identities: []));
      await _pump(tester, SecurityCenterPage(deps: env.deps()),
          size: const Size(390, 1400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(_k('sec-revoke-others'));
      await tester.tap(_k('sec-revoke-others'));
      await tester.pumpAndSettle();
      await tester.tap(_k('confirm-ok'));
      await tester.pumpAndSettle();
      expect(env.security.log, contains('revoke-others:clerk'));
    });

    for (final locale in const [Locale('ru'), Locale('kk')]) {
      for (final dark in [false, true]) {
        testWidgets(
            'full center at 320dp / 1.5x / ${locale.languageCode} / ${dark ? 'dark' : 'light'}: no overflow',
            (tester) async {
          final env = _Env();
          env.config = const PhoneV2Config(
              loginEnabled: true, verificationEnabled: true);
          await env.signIn(capabilities: {
            'changePhone': true,
            'changePassword': true,
            'recoveryCodes': true,
          });
          await _pump(tester, SecurityCenterPage(deps: env.deps()),
              locale: locale,
              size: const Size(320, 640),
              textScale: 1.5,
              brightness: dark ? Brightness.dark : Brightness.light);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('phone verification (explicit, only from the center)', () {
    testWidgets('opening the page sends nothing; the button does',
        (tester) async {
      final env = _Env();
      await env.signIn(status: PhoneStatus.unverified);
      await _pump(tester, PhoneVerificationPage(deps: env.deps()));
      expect(env.otp.log, isEmpty);
      await tester.enterText(_k('verify-phone'), '7011234567');
      await tester.pump();
      expect(env.otp.log, isEmpty, reason: 'typing the number sends no SMS');
      await tester.tap(_k('verify-send'));
      await tester.pumpAndSettle();
      expect(env.otp.log, ['verification-request']);
      await tester.enterText(_k('otp-code'), '123456');
      await tester.tap(_k('otp-submit'));
      await tester.pumpAndSettle();
      expect(env.auth.session!.authState!.phoneStatus, PhoneStatus.verified);
      expect(_k('verify-done'), findsOneWidget);
    });

    testWidgets('phone_claim_required opens the honest claim explanation',
        (tester) async {
      final env = _Env();
      await env.signIn(status: PhoneStatus.unverified);
      env.otp.failComplete =
          const AccountSecurityException('phone_claim_required');
      await _pump(tester, PhoneVerificationPage(deps: env.deps()));
      await tester.enterText(_k('verify-phone'), '7011234567');
      await tester.tap(_k('verify-send'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('otp-code'), '123456');
      await tester.tap(_k('otp-submit'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining(
              'Аккаунты не объединяются, данные не переносятся'),
          findsOneWidget);
      expect(_k('claim-attach'), findsOneWidget);
      expect(_k('claim-create'), findsOneWidget);
      expect(find.textContaining('в него не переносятся'), findsOneWidget);
    });

    testWidgets('resend is blocked by the SERVER cooldown, no auto-resend',
        (tester) async {
      final env = _Env();
      await env.signIn(status: PhoneStatus.unverified);
      await _pump(tester, PhoneVerificationPage(deps: env.deps()));
      await tester.enterText(_k('verify-phone'), '7011234567');
      await tester.tap(_k('verify-send'));
      await tester.pumpAndSettle();
      final resend = tester.widget<TextButton>(find.descendant(
          of: _k('otp-resend'), matching: find.byType(TextButton)));
      expect(resend.onPressed, isNull);
      expect(env.otp.log.length, 1);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('reauth gate + unavailable sections', () {
    testWidgets('passwordReauthEnabled=false hides every reauth operation',
        (tester) async {
      final env = _Env();
      env.config = const PhoneV2Config(loginEnabled: true);
      await env.signIn(capabilities: {
        'changePassword': true,
        'changePhone': true,
        'recoveryCodes': true,
      });
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      for (final k in [
        'sec-reissue-key',
        'sec-change-password',
        'sec-change-phone',
        'sec-recovery-codes'
      ]) {
        expect(_k(k), findsNothing, reason: k);
      }
      expect(_k('sec-logout'), findsOneWidget);
    });

    testWidgets(
        '404 on /me/sessions and /me/security: no red error, no section',
        (tester) async {
      final env = _Env();
      await env.signIn();
      const notFound = AccountSecurityException('http_error', statusCode: 404);
      env.security.sessionsFailure = notFound;
      env.security.failLoadSecurity = notFound;
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(find.text('Устройства'), findsNothing);
      expect(_k('sec-sessions-retry'), findsNothing);
      expect(find.textContaining('временно недоступен'), findsNothing);
      expect(_k('sec-logout'), findsOneWidget);
    });

    testWidgets('a 5xx stays an honest error, shown once', (tester) async {
      final env = _Env();
      await env.signIn();
      const down = AccountSecurityException('auth_temporarily_unavailable',
          statusCode: 503);
      env.security.sessionsFailure = down;
      env.security.failLoadSecurity = down;
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(_k('sec-sessions-retry'), findsOneWidget);
      expect(find.textContaining('временно недоступен'), findsOneWidget);
    });
  });

  group('phone verification deadline hint (server field only)', () {
    Future<void> open(WidgetTester tester, Object? deadline,
        {PhoneStatus status = PhoneStatus.unverified,
        Locale locale = const Locale('ru')}) async {
      final env = _Env();
      await env.signIn();
      env.auth.applyAuthState(AuthState(
          phoneStatus: status,
          hasPassword: true,
          phoneVerificationDeadlineAt: deadline is DateTime ? deadline : null));
      await _pump(tester, SecurityCenterPage(deps: env.deps()), locale: locale);
      await tester.pumpAndSettle();
    }

    testWidgets('shown for a future server deadline (RU and KK)',
        (tester) async {
      final d = DateTime.now().toUtc().add(const Duration(days: 20));
      await open(tester, d);
      expect(_k('sec-phone-deadline'), findsOneWidget);
      expect(find.textContaining('Подтвердите номер до'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(tester, d, locale: const Locale('kk'));
      expect(find.textContaining('дейін растаңыз'), findsOneWidget);
    });

    testWidgets('absent, past or verified => nothing', (tester) async {
      await open(tester, null);
      expect(_k('sec-phone-deadline'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await open(
          tester, DateTime.now().toUtc().subtract(const Duration(days: 1)));
      expect(_k('sec-phone-deadline'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await open(tester, DateTime.now().toUtc().add(const Duration(days: 5)),
          status: PhoneStatus.verified);
      expect(_k('sec-phone-deadline'), findsNothing);
    });
  });

  group('unconfirmed key call to action', () {
    testWidgets('shown honestly, shows the stored key, clears on confirm',
        (tester) async {
      final env = _Env();
      await env.signIn();
      final store = MemoryHandleStore()
        ..data['fx-user'] = 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5'
        ..unconfirmed.add('fx-user');
      final auth = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: env.phoneRepo,
        recoveryHandleStore: store,
        phonePasswordAllowed: () => true,
      );
      await auth.signInWithPhonePassword(
          phone: '+7 (701) 123-45-67', password: 'correct horse battery');
      auth.applyAuthState(const AuthState(
          phoneStatus: PhoneStatus.unverified, hasPassword: true));
      final deps = SecurityDeps(
        security: env.security,
        otp: env.otp,
        auth: auth,
        secretScreen: env.secret,
        config: env.config,
        consentVersion: 'v1-test',
        now: () => DateTime(2026, 5, 1, 12),
      );
      await _pump(tester, SecurityCenterPage(deps: deps));
      await tester.pumpAndSettle();
      expect(_k('sec-key-unconfirmed'), findsOneWidget);
      await tester.tap(_k('sec-key-show'));
      await tester.pumpAndSettle();
      expect(find.textContaining('FX7K9'), findsWidgets);
      expect(store.unconfirmed, isNotEmpty, reason: 'only confirm clears it');
    });

    testWidgets('no flag => no call to action', (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(_k('sec-key-unconfirmed'), findsNothing);
    });
  });

  group('sign-in methods link/unlink', () {
    testWidgets('link Google needs a fresh provider token; never auto',
        (tester) async {
      final env = _Env();
      await env.signIn();
      env.security.snapshot = const AccountSecuritySnapshot(
        hasPassword: true,
        signInMethods: SignInMethods(identities: []),
      );
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(env.methods.log, isEmpty, reason: 'opening sends nothing');
      await tester.tap(_k('sec-link-google'));
      await tester.pumpAndSettle();
      expect(env.methods.log, ['link:clerk-fresh']);
    });

    testWidgets('last method cannot be unlinked; two can', (tester) async {
      final env = _Env();
      await env.signIn();
      env.security.snapshot = const AccountSecuritySnapshot(
        hasPassword: true,
        signInMethods: SignInMethods(
            identities: [SignInIdentity(id: 'g1', method: 'google')]),
      );
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(_k('sec-unlink-g1')).onPressed, isNull);
      await tester.pumpWidget(const SizedBox());
      env.security.snapshot = const AccountSecuritySnapshot(
        hasPassword: true,
        signInMethods: SignInMethods(identities: [
          SignInIdentity(id: 'g1', method: 'google'),
          SignInIdentity(id: 'a1', method: 'apple'),
        ]),
      );
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      await tester.tap(_k('sec-unlink-g1'));
      await tester.pumpAndSettle();
      await tester.tap(_k('confirm-ok'));
      await tester.pumpAndSettle();
      expect(env.methods.log, ['unlink:g1:clerk-fresh']);
    });

    testWidgets('identity_belongs_to_other_account: calm, no merge',
        (tester) async {
      final env = _Env();
      await env.signIn();
      env.methods.failWith = 'identity_belongs_to_other_account';
      await _pump(tester, SecurityCenterPage(deps: env.deps()));
      await tester.pumpAndSettle();
      await tester.tap(_k('sec-link-google'));
      await tester.pumpAndSettle();
      expect(find.textContaining('не объединяются'), findsOneWidget);
    });

    testWidgets('no repository => no link/unlink controls', (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(
          tester, SecurityCenterPage(deps: env.deps(withMethods: false)));
      await tester.pumpAndSettle();
      expect(_k('sec-link-google'), findsNothing);
    });
  });

  group('password change page', () {
    testWidgets('mismatch blocks, success shows done and adopts the bundle',
        (tester) async {
      final env = _Env();
      await env.signIn(capabilities: {'changePassword': true});
      await _pump(tester, PasswordChangePage(deps: env.deps()));
      await tester.enterText(_k('pwchange-new'), 'new new new new 1');
      await tester.enterText(_k('pwchange-repeat'), 'different value 1');
      await tester.pump();
      expect(find.text('Пароли не совпадают.'), findsOneWidget);
      await tester.enterText(_k('pwchange-repeat'), 'new new new new 1');
      await tester.pump();
      await tester.tap(_k('pwchange-submit'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('reauth-password'), 'current password 1');
      await tester.tap(_k('reauth-submit'));
      await tester.pumpAndSettle();
      expect(env.security.log, ['reauth:password_change', 'change-password']);
      expect(_k('pwchange-done'), findsOneWidget);
    });

    testWidgets('a short new password never reaches the repository',
        (tester) async {
      final env = _Env();
      await env.signIn(capabilities: {'changePassword': true});
      await _pump(tester, PasswordChangePage(deps: env.deps()));
      await tester.enterText(_k('pwchange-new'), 'short');
      await tester.enterText(_k('pwchange-repeat'), 'short');
      await tester.tap(_k('pwchange-submit'));
      await tester.pumpAndSettle();
      expect(env.security.log, isEmpty);
      expect(find.textContaining('Минимум 12'), findsOneWidget);
    });
  });

  group('recovery codes (shown once)', () {
    testWidgets('rotation shows codes on a protected screen, then drops them',
        (tester) async {
      final env = _Env();
      await env.signIn(capabilities: {'recoveryCodes': true});
      await _pump(tester, RecoveryCodesPage(deps: env.deps()));
      await tester.tap(_k('codes-start'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('reauth-password'), 'a password 1234');
      await tester.tap(_k('reauth-submit'));
      await tester.pumpAndSettle();
      expect(env.security.log, contains('reauth:recovery_code_enroll'));
      expect(env.security.log, contains('codes-request'));
      await tester.enterText(_k('otp-code'), '123456');
      await tester.tap(_k('otp-submit'));
      await tester.pumpAndSettle();
      expect(find.text('AAAA-1111'), findsOneWidget);
      expect(env.secret.events, contains('secure:true'));
      await tester.pumpWidget(const SizedBox());
      expect(env.secret.events, contains('secure:false'));
    });

    testWidgets('a lost completion answer warns the old set may be revoked',
        (tester) async {
      final env = _Env();
      await env.signIn(capabilities: {'recoveryCodes': true});
      await _pump(tester, RecoveryCodesPage(deps: env.deps()));
      await tester.tap(_k('codes-start'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('reauth-password'), 'a password 1234');
      await tester.tap(_k('reauth-submit'));
      await tester.pumpAndSettle();
      env.security.failWith =
          const AccountSecurityException('network', outcomeUnknown: true);
      await tester.enterText(_k('otp-code'), '123456');
      await tester.tap(_k('otp-submit'));
      await tester.pumpAndSettle();
      expect(find.textContaining('мог быть отозван'), findsOneWidget);
      expect(env.security.log.where((l) => l == 'codes-complete').length, 1);
    });
  });

  group('deletion by password (third branch)', () {
    Future<void> pumpDeletion(WidgetTester tester, _FakeDelRepo repo,
        {bool? password}) async {
      await _pump(
        tester,
        AccountDeletionPage(
          repository: repo,
          passwordAvailable: password,
          hasPhoneIdentity: false,
          hasProviderIdentity: false,
          requestPasswordProof: (_) async => ReauthProof(
              value: 'p',
              purpose: ReauthPurpose.accountDeletion,
              expiresAt: DateTime.now().add(const Duration(minutes: 5))),
        ),
        size: const Size(390, 1400),
      );
    }

    testWidgets('absent without the capability (legacy UI unchanged)',
        (tester) async {
      await pumpDeletion(tester, _FakeDelRepo(), password: false);
      expect(_k('deletion-password'), findsNothing);
    });

    testWidgets('works for an unverified account and keeps the confirmation',
        (tester) async {
      final repo = _FakeDelRepo();
      await pumpDeletion(tester, repo, password: true);
      expect(tester.widget<PrimaryButton>(_k('deletion-password')).onPressed,
          isNull,
          reason: 'needs the explicit understanding checkbox first');
      await tester.tap(_k('deletion-understood'));
      await tester.pump();
      await tester.tap(_k('deletion-password'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['password']);
      expect(_k('deletion-done'), findsOneWidget);
    });

    testWidgets('proof rejected: message shown, form kept', (tester) async {
      final repo = _FakeDelRepo()
        ..error = const AccountDeletionException('Подтвердите пароль ещё раз.',
            reauthenticationFailed: true);
      await pumpDeletion(tester, repo, password: true);
      await tester.tap(_k('deletion-understood'));
      await tester.pump();
      await tester.tap(_k('deletion-password'));
      await tester.pumpAndSettle();
      expect(_k('deletion-error'), findsOneWidget);
      expect(_k('deletion-password'), findsOneWidget);
    });
  });

  group('320dp / 1.5x text: password change and deletion states', () {
    ReauthProof proof(ReauthPurpose purpose) => ReauthProof(
        value: 'p',
        purpose: purpose,
        expiresAt: DateTime.now().add(const Duration(minutes: 5)));

    for (final locale in const [Locale('ru'), Locale('kk')]) {
      for (final dark in [false, true]) {
        final tag = '${locale.languageCode} / ${dark ? 'dark' : 'light'}';

        testWidgets('password change: form, mismatch and done ($tag)',
            (tester) async {
          final env = _Env();
          await env.signIn(capabilities: {'changePassword': true});
          await _pump(tester, PasswordChangePage(deps: env.deps()),
              locale: locale,
              size: const Size(320, 640),
              textScale: 1.5,
              brightness: dark ? Brightness.dark : Brightness.light);
          expect(tester.takeException(), isNull, reason: 'form');
          await tester.enterText(_k('pwchange-new'), 'new new new new 1');
          await tester.enterText(_k('pwchange-repeat'), 'different value 1');
          await tester.pump();
          expect(tester.takeException(), isNull, reason: 'mismatch error');
          await tester.enterText(_k('pwchange-repeat'), 'new new new new 1');
          await tester.pump();
          await tester.ensureVisible(_k('pwchange-submit'));
          await tester.tap(_k('pwchange-submit'));
          await tester.pumpAndSettle();
          await tester.enterText(_k('reauth-password'), 'current password 1');
          await tester.tap(_k('reauth-submit'));
          await tester.pumpAndSettle();
          expect(_k('pwchange-done'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'done');
        });

        testWidgets('deletion: form, blocked and done ($tag)', (tester) async {
          final repo = _FakeDelRepo();
          await _pump(
            tester,
            AccountDeletionPage(
              repository: repo,
              passwordAvailable: true,
              hasPhoneIdentity: false,
              hasProviderIdentity: false,
              requestPasswordProof: (_) async =>
                  proof(ReauthPurpose.accountDeletion),
            ),
            locale: locale,
            size: const Size(320, 640),
            textScale: 1.5,
            brightness: dark ? Brightness.dark : Brightness.light,
          );
          expect(tester.takeException(), isNull, reason: 'form');
          await _scrollTo(tester, _k('deletion-understood'));
          await tester.tap(_k('deletion-understood'));
          await tester.pump();
          repo.error = const AccountDeletionException(
              'Сейчас аккаунт удалить нельзя.',
              blockers: [AccountDeletionBlocker.validTicket]);
          await _scrollTo(tester, _k('deletion-password'));
          await tester.tap(_k('deletion-password'));
          await tester.pumpAndSettle();
          expect(_k('deletion-error'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'blocked');
          repo.error = null;
          await _scrollTo(tester, _k('deletion-password'));
          await tester.tap(_k('deletion-password'));
          await tester.pumpAndSettle();
          expect(_k('deletion-done'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'done');
        });

        testWidgets('deletion after cold start: loading ($tag)',
            (tester) async {
          final env = _Env();
          await env.signIn(capabilities: {'deleteWithPassword': true});
          env.phoneRepo.configGate = Completer<void>();
          env.phoneRepo.configResult = env.config;
          Future<void> pumpCold() => _pump(
                tester,
                AccountDeletionPage(
                  repository: _FakeDelRepo(),
                  authController: env.auth,
                  passwordFlowWired: true,
                  hasPhoneIdentity: false,
                ),
                locale: locale,
                size: const Size(320, 640),
                textScale: 1.5,
                brightness: dark ? Brightness.dark : Brightness.light,
              );
          await pumpCold();
          await _scrollTo(tester, _k('deletion-config-loading'));
          expect(tester.takeException(), isNull, reason: 'loading');
          env.phoneRepo.configGate!.complete();
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'loaded');
        });

        testWidgets('deletion after cold start: config read failed ($tag)',
            (tester) async {
          final env = _Env();
          await env.signIn(capabilities: {'deleteWithPassword': true});
          env.phoneRepo.failWith = const PhonePasswordException('network');
          await _pump(
            tester,
            AccountDeletionPage(
              repository: _FakeDelRepo(),
              authController: env.auth,
              passwordFlowWired: true,
              hasPhoneIdentity: false,
            ),
            locale: locale,
            size: const Size(320, 640),
            textScale: 1.5,
            brightness: dark ? Brightness.dark : Brightness.light,
          );
          await tester.pumpAndSettle();
          await _scrollTo(tester, _k('deletion-config-retry'));
          expect(tester.takeException(), isNull, reason: 'failed');
        });
      }
    }
  });

  group('deletion after cold start (FL-UX-01)', () {
    // After a restart the session comes from storage and the sign-in screen
    // (which reads the V2 switches) never ran, so the controller still holds
    // the fail-closed default config.
    Future<_Env> coldStart({bool configFails = false}) async {
      final env = _Env();
      await env.signIn(capabilities: {'deleteWithPassword': true});
      expect(env.auth.phoneV2Config.passwordReauthEnabled, isFalse);
      if (configFails) {
        env.phoneRepo.failWith = const PhonePasswordException('network');
      } else {
        env.phoneRepo.configResult = env.config;
      }
      return env;
    }

    Future<void> pumpCold(WidgetTester tester, _Env env, _FakeDelRepo repo) =>
        _pump(
          tester,
          AccountDeletionPage(
            repository: repo,
            authController: env.auth,
            passwordFlowWired: true,
            hasPhoneIdentity: false,
            requestPasswordProof: (_) async => ReauthProof(
                value: 'p',
                purpose: ReauthPurpose.accountDeletion,
                expiresAt: DateTime.now().add(const Duration(minutes: 5))),
          ),
          size: const Size(390, 1400),
        );

    testWidgets('password account gets the password option, never Google/Apple',
        (tester) async {
      final env = await coldStart();
      final repo = _FakeDelRepo();
      env.phoneRepo.configGate = Completer<void>(); // config read stays pending
      await pumpCold(tester, env, repo);
      expect(_k('deletion-config-loading'), findsOneWidget);
      expect(_k('deletion-google'), findsNothing);
      expect(_k('deletion-password'), findsNothing);
      env.phoneRepo.configGate!.complete();
      await tester.pumpAndSettle();
      expect(_k('deletion-password'), findsOneWidget);
      expect(_k('deletion-google'), findsNothing);
      await tester.tap(_k('deletion-understood'));
      await tester.pump();
      await tester.tap(_k('deletion-password'));
      await tester.pumpAndSettle();
      expect(repo.calls, ['password']);
      expect(_k('deletion-done'), findsOneWidget);
    });

    testWidgets('config read fails: retry, not a wrong provider screen',
        (tester) async {
      final env = await coldStart(configFails: true);
      await pumpCold(tester, env, _FakeDelRepo());
      await tester.pumpAndSettle();
      expect(_k('deletion-config-error'), findsOneWidget);
      expect(_k('deletion-google'), findsNothing);
      env.phoneRepo.failWith = null;
      env.phoneRepo.configResult = env.config;
      await tester.tap(_k('deletion-config-retry'));
      await tester.pumpAndSettle();
      expect(_k('deletion-password'), findsOneWidget);
    });
  });

  group('gateway recovery gating', () {
    Future<void> pumpFlow(WidgetTester tester, _Env env,
        {bool withBuilder = true}) async {
      env.auth = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: env.phoneRepo,
        recoveryHandleStore: MemoryHandleStore(),
        phonePasswordAllowed: () => true,
      );
      await _pump(
        tester,
        PhonePasswordFlowPage(
          controller: env.auth,
          consentVersion: 'v1',
          secretScreen: env.secret,
          initialStep: PhoneV2Step.gateway,
          initialPhone: '7011234567',
          recoveryPageBuilder: withBuilder
              ? (context, phone) => const Scaffold(
                  body:
                      Center(child: Text('recovery-page', key: ValueKey('rp'))))
              : null,
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('server enables recovery + OTP transport: real flow opens',
        (tester) async {
      final env = _Env();
      env.phoneRepo.configResult = const PhoneV2Config(
          loginEnabled: true, recoveryEnabled: true, otpTransports: ['sms']);
      await pumpFlow(tester, env);
      await tester.tap(_k('v2-gateway-forgot'));
      await tester.pumpAndSettle();
      expect(_k('rp'), findsOneWidget);
      expect(_k('v2-recovery-info'), findsNothing);
    });

    testWidgets('recovery on but NO transport: honest dialog, no flow',
        (tester) async {
      final env = _Env();
      env.phoneRepo.configResult =
          const PhoneV2Config(loginEnabled: true, recoveryEnabled: true);
      await pumpFlow(tester, env);
      await tester.tap(_k('v2-gateway-forgot'));
      await tester.pumpAndSettle();
      expect(_k('v2-recovery-info'), findsOneWidget);
      expect(_k('rp'), findsNothing);
    });

    testWidgets('recovery disabled: honest dialog even with a builder',
        (tester) async {
      final env = _Env();
      env.phoneRepo.configResult = const PhoneV2Config(
          loginEnabled: true, recoveryEnabled: false, otpTransports: ['sms']);
      await pumpFlow(tester, env);
      await tester.tap(_k('v2-gateway-forgot'));
      await tester.pumpAndSettle();
      expect(_k('v2-recovery-info'), findsOneWidget);
    });
  });

  group('password recovery page', () {
    testWidgets('request -> code + proof + new password -> signed in',
        (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(tester, PasswordRecoveryPage(deps: env.deps()));
      expect(env.otp.log, isEmpty, reason: 'nothing sent on open');
      await tester.enterText(_k('recovery-phone'), '7011234567');
      await tester.tap(_k('recovery-send'));
      await tester.pumpAndSettle();
      expect(env.otp.log, ['recovery-request']);
      expect(find.textContaining('Если для этого номера возможно'),
          findsOneWidget);
      await tester.enterText(_k('recovery-backup-code'), 'RC-1');
      await tester.enterText(_k('recovery-new-password'), 'new new new new 1');
      await tester.enterText(
          _k('recovery-repeat-password'), 'new new new new 1');
      await tester.enterText(_k('otp-code'), '123456');
      await tester.tap(_k('otp-submit'));
      await tester.pumpAndSettle();
      expect(env.otp.log, contains('recovery-complete'));
      expect(env.auth.session!.user!.id, 'recovered');
    });

    testWidgets('missing independent proof never reaches the server',
        (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(tester, PasswordRecoveryPage(deps: env.deps()));
      await tester.enterText(_k('recovery-phone'), '7011234567');
      await tester.tap(_k('recovery-send'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('recovery-new-password'), 'new new new new 1');
      await tester.enterText(
          _k('recovery-repeat-password'), 'new new new new 1');
      await tester.enterText(_k('otp-code'), '123456');
      await tester.tap(_k('otp-submit'));
      await tester.pumpAndSettle();
      expect(env.otp.log, ['recovery-request']);
      expect(
          find.textContaining('дополнительное подтверждение'), findsOneWidget);
    });
  });

  group('entry point', () {
    testWidgets('absent when the V2 flag is off (default build)',
        (tester) async {
      await _pump(tester, const Scaffold(body: SecurityCenterEntry()));
      expect(_k('profile-security-center'), findsNothing);
    });

    testWidgets('present and opens the center when deps exist', (tester) async {
      final env = _Env();
      await env.signIn();
      await _pump(
          tester, Scaffold(body: SecurityCenterEntry(deps: env.deps())));
      expect(_k('profile-security-center'), findsOneWidget);
      await tester.tap(_k('profile-security-center'));
      await tester.pumpAndSettle();
      expect(find.byType(SecurityCenterPage), findsOneWidget);
    });
  });
}

class _FakeDelRepo implements AccountDeletionRepository {
  final calls = <String>[];
  AccountDeletionException? error;
  @override
  Future<void> completeLocalCleanup() async {}
  @override
  Future<AccountDeletionOutcome> deleteAccount(String t,
      {String? appleAuthorizationCode}) async {
    calls.add('google');
    return const AccountDeletionOutcome(identityDeletionPending: false);
  }

  @override
  Future<AccountDeletionOutcome> deleteAccountWithPhoneCode(
      {required String verificationId, required String code}) async {
    calls.add('phone');
    return const AccountDeletionOutcome(identityDeletionPending: false);
  }

  @override
  Future<AccountDeletionOutcome> deleteAccountWithPassword(
      ReauthProof proof) async {
    calls.add('password');
    if (error != null) throw error!;
    return const AccountDeletionOutcome(identityDeletionPending: false);
  }
}
