import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';

import '../../../helpers/fake_phone_password.dart';
import '../../../helpers/test_app_harness.dart';

const _pw = 'correct horse battery';

class _Env {
  _Env({PhoneV2Config? config}) {
    repo.configResult = config ?? repo.configResult;
    controller = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: repo,
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
  }
  final repo = FakePhonePasswordRepository();
  final secret = FakeSecretScreen();
  late final MobileAuthController controller;
}

Future<void> _pump(
  WidgetTester tester,
  _Env env, {
  PhoneV2Step step = PhoneV2Step.phone,
  String phone = '',
  Locale locale = const Locale('ru'),
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
  double textScale = 1.0,
  Widget Function(BuildContext, String)? recoveryPageBuilder,
  ValueChanged<String>? onPhoneOtp,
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
  await tester.pumpWidget(buildTestApp(
    locale: locale,
    child: PhonePasswordFlowPage(
      controller: env.controller,
      consentVersion: 'v1-test',
      secretScreen: env.secret,
      initialStep: step,
      initialPhone: phone,
      recoveryPageBuilder: recoveryPageBuilder,
      onPhoneOtp: onPhoneOtp,
    ),
  ));
  await tester.pump();
  await tester.pump();
}

void main() {
  group('phone entry', () {
    testWidgets('mask is applied and Continue needs a valid KZ number',
        (tester) async {
      final env = _Env();
      await _pump(tester, env);
      await tester.enterText(find.byKey(const ValueKey('v2-phone')), '7011234');
      await tester.pump();
      expect(find.text('+7 (701) 123-4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-signin-submit')), findsNothing,
          reason: 'incomplete number must not proceed');

      await tester.enterText(
          find.byKey(const ValueKey('v2-phone')), '77011234567');
      await tester.pump();
      expect(find.text('+7 (701) 123-45-67'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-signin-submit')), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-phone')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('v2-back')));
      await tester.pumpAndSettle();
      final phoneField =
          tester.widget<TextField>(find.byKey(const ValueKey('v2-phone')));
      expect(phoneField.controller!.text, '+7 (701) 123-45-67');
    });

    testWidgets('no network call happens on phone entry', (tester) async {
      final env = _Env();
      await _pump(tester, env, phone: '+77011234567');
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(env.repo.calls, 0);
    });
  });

  group('configured phone actions', () {
    testWidgets('OTP opens only after tap and receives the entered number',
        (tester) async {
      final env = _Env();
      String? requestedPhone;
      await _pump(
        tester,
        env,
        onPhoneOtp: (phone) => requestedPhone = phone,
      );
      await tester.enterText(
          find.byKey(const ValueKey('v2-phone')), '77011234567');
      await tester.pump();
      expect(find.byKey(const ValueKey('v2-phone-password')), findsOneWidget);
      expect(env.repo.calls, 0);
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(requestedPhone, '+7 (701) 123-45-67');
      expect(env.repo.calls, 0);
    });

    testWidgets('disabled recovery is hidden, enabled branches stay reachable',
        (tester) async {
      final env = _Env(
        config: const PhoneV2Config(
          loginEnabled: true,
          registrationEnabled: true,
          resumeEnabled: true,
        ),
      );
      await _pump(tester, env, phone: '+77011234567');
      await tester.enterText(
          find.byKey(const ValueKey('v2-phone')), '77011234567');
      await tester.tap(find.byKey(const ValueKey('v2-phone-create')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-create-submit')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-signin-submit')), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-signin-forgot')), findsNothing);
      expect(find.byKey(const ValueKey('v2-signin-use-key')), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-signin-create')), findsOneWidget);
      expect(find.text('Вход по номеру'), findsNothing);
    });

    testWidgets('no phone config keeps the continue action disabled',
        (tester) async {
      final env = _Env(config: PhoneV2Config.disabled);
      await _pump(tester, env, phone: '+77011234567');
      final button = tester
          .widget<InkWell>(find.byKey(const ValueKey('v2-phone-continue')));
      expect(button.onTap, isNull);
      expect(find.byKey(const ValueKey('v2-signin-submit')), findsNothing);
      expect(find.text('Вход по номеру'), findsNothing);
    });
  });

  group('enter password', () {
    testWidgets('Forgot password follows the configured recovery capability',
        (tester) async {
      for (final enabled in [false, true]) {
        final env = _Env(
          config: PhoneV2Config(
            loginEnabled: true,
            recoveryEnabled: enabled,
            otpTransports: enabled ? const ['sms'] : const [],
          ),
        );
        await _pump(
          tester,
          env,
          step: PhoneV2Step.signIn,
          phone: '+77011234567',
          recoveryPageBuilder: (context, phone) =>
              Scaffold(body: Text('Recovery: $phone')),
        );
        await tester.pumpAndSettle();
        if (enabled) {
          await tester
              .ensureVisible(find.byKey(const ValueKey('v2-signin-forgot')));
          await tester.tap(find.byKey(const ValueKey('v2-signin-forgot')));
          await tester.pumpAndSettle();
          expect(find.textContaining('Recovery: +7'), findsOneWidget);
        } else {
          expect(find.byKey(const ValueKey('v2-signin-forgot')), findsNothing);
        }
        expect(env.repo.calls, 0);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('disabled below 12 chars, one request on double tap',
        (tester) async {
      final env = _Env();
      env.repo.gate = Completer<void>();
      await _pump(tester, env, step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('v2-password')), 'short');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pump();
      expect(env.repo.calls, 0);

      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')),
          warnIfMissed: false);
      await tester.pump();
      expect(env.repo.calls, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget,
          reason: 'loading state');
      env.repo.gate!.complete();
      await tester.pumpAndSettle();
      expect(env.controller.isAuthenticated, isTrue);
    });

    testWidgets('wrong credentials: neutral text, input kept', (tester) async {
      final env = _Env();
      env.repo.failWith = const PhonePasswordException('invalid_credentials');
      await _pump(tester, env, step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      env.repo.failWith = const PhonePasswordException('invalid_credentials');
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Неверный номер или пароль.'), findsOneWidget);
      final field = tester.widget<TextField>(find.descendant(
          of: find.byKey(const ValueKey('v2-password')),
          matching: find.byType(TextField)));
      expect(field.controller!.text, _pw);
      expect(field.obscureText, isTrue);
      expect(field.autofillHints, contains(AutofillHints.password));
      expect(field.autocorrect, isFalse);
    });

    testWidgets('account-key action is available before a failed sign-in',
        (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-signin-use-key')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-signin-use-key')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-handle')), findsOneWidget);
      expect(env.repo.calls, 0);
    });

    testWidgets('network error keeps input and says so', (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      env.repo.failWith = const PhonePasswordException('network');
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Нет соединения'), findsOneWidget);
    });

    testWidgets('rate limit shows seconds and blocks the button',
        (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      env.repo.failWith =
          const PhonePasswordException('rate_limited', retryAfterSeconds: 3);
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Повторите через 3 сек'), findsOneWidget);
      env.repo.failWith = null;
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pump();
      expect(env.repo.calls, 1, reason: 'cooldown blocks a retry');
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pumpAndSettle();
      expect(env.repo.calls, 2);
    });

    testWidgets('show/hide password toggle works', (tester) async {
      await _pump(tester, _Env(),
          step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      TextField field() => tester.widget<TextField>(find.descendant(
          of: find.byKey(const ValueKey('v2-password')),
          matching: find.byType(TextField)));
      expect(field().obscureText, isTrue);
      await tester.tap(find.byKey(const ValueKey('v2-password')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-toggle-password')));
      await tester.pump();
      expect(field().obscureText, isFalse);
    });
  });

  group('create + account key', () {
    testWidgets('needs consent; then key screen blocks until confirmed',
        (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.create, phone: '+77011234567');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      expect(find.textContaining('Введено: 21 из 12'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pump();
      expect(env.repo.calls, 0, reason: 'consent missing');

      final field = tester.widget<TextField>(find.descendant(
          of: find.byKey(const ValueKey('v2-password')),
          matching: find.byType(TextField)));
      expect(field.autofillHints, contains(AutofillHints.newPassword));

      await tester.tap(find.byKey(const ValueKey('v2-consent')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pumpAndSettle();
      expect(env.repo.log.single, startsWith('register:+7701'));

      // One-time key screen; the app has NOT been entered yet.
      expect(find.byKey(const ValueKey('v2-key-text')), findsOneWidget);
      expect(find.text('FX7K9-M2PQ4-R8T0V-WXY3Z-3A5B6-C5'), findsOneWidget);
      expect(env.controller.isAuthenticated, isFalse);
      expect(env.secret.events, contains('secure:true'));
      expect(find.textContaining('ТОТ ЖЕ'), findsOneWidget);
      expect(find.textContaining('перестанет работать'), findsOneWidget);

      // Continue is disabled until the user confirms.
      await tester.tap(find.byKey(const ValueKey('v2-key-continue')));
      await tester.pump();
      expect(env.controller.isAuthenticated, isFalse);

      await tester.tap(find.byKey(const ValueKey('v2-key-copy')));
      await tester.pump();
      expect(env.secret.events, contains('copy'));
      await tester.tap(find.byKey(const ValueKey('v2-key-share')));
      await tester.pump();
      expect(env.secret.events, contains('share'));

      await tester.tap(find.byKey(const ValueKey('v2-key-saved')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-key-continue')));
      await tester.pump();
      expect(env.controller.isAuthenticated, isTrue);
    });

    testWidgets('credential_unavailable shows the neutral create error',
        (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.create, phone: '+77011234567');
      await tester.pumpAndSettle();
      env.repo.failWith =
          const PhonePasswordException('credential_unavailable');
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.tap(find.byKey(const ValueKey('v2-consent')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Не удалось создать аккаунт. Попробуйте войти или восстановить пароль.'),
          findsOneWidget);
    });

    testWidgets('the key screen can always be left via sign-out',
        (tester) async {
      var out = 0;
      await tester.pumpWidget(buildTestApp(
        child: AccountKeySavePage(
          handle: 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5',
          secretScreen: FakeSecretScreen(),
          onConfirmed: () {},
          onSignOut: () => out++,
        ),
      ));
      await tester.ensureVisible(find.byKey(const ValueKey('v2-key-signout')));
      await tester.tap(find.byKey(const ValueKey('v2-key-signout')));
      expect(out, 1);
    });

    testWidgets('secure flag is released when the key screen goes away',
        (tester) async {
      final env = _Env();
      await tester.pumpWidget(buildTestApp(
        child: AccountKeySavePage(
          handle: 'ABCD1234EFGH5678J',
          secretScreen: env.secret,
          onConfirmed: () {},
        ),
      ));
      expect(env.secret.events, ['secure:true']);
      await tester.pumpWidget(buildTestApp(child: const SizedBox()));
      expect(env.secret.events, ['secure:true', 'secure:false']);
    });
  });

  group('resume', () {
    testWidgets('signs in with a typed key (spaces tolerated)', (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.resume);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('v2-handle')),
          'fx7k9-m2pq4 r8t0v wxy3z 3a5b6-c5');
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-resume-submit')));
      await tester.pumpAndSettle();
      expect(env.repo.log.single, 'resume:FX7K9M2PQ4R8T0VWXY3Z3A5B6C5');
      expect(env.controller.isAuthenticated, isTrue);
    });
  });

  group('layout matrix: RU/KK x light/dark x 320dp x text 1.5', () {
    for (final step in PhoneV2Step.values) {
      for (final locale in const [Locale('ru'), Locale('kk')]) {
        for (final brightness in Brightness.values) {
          testWidgets(
              '${step.name} ${locale.languageCode} ${brightness.name} 320dp x1.5',
              (tester) async {
            final env = _Env();
            await _pump(
              tester,
              env,
              step: step,
              phone: '+77011234567',
              locale: locale,
              brightness: brightness,
              size: const Size(320, 640),
              textScale: 1.5,
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            // Touch targets: every tappable button/checkbox is >= 48dp tall.
            for (final key in [
              'v2-phone-continue',
              'v2-signin-submit',
              'v2-create-submit',
              'v2-resume-submit',
            ]) {
              final f = find.byKey(ValueKey(key));
              if (f.evaluate().isEmpty) continue;
              expect(tester.getSize(f).height, greaterThanOrEqualTo(48),
                  reason: key);
            }
          });
        }
      }
    }

    for (final locale in const [Locale('ru'), Locale('kk')]) {
      testWidgets('key screen ${locale.languageCode} 320dp x1.5 dark',
          (tester) async {
        final env = _Env();
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          tester.platformDispatcher.clearAllTestValues();
        });
        await tester.pumpWidget(buildTestApp(
          locale: locale,
          child: AccountKeySavePage(
            handle: 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5',
            secretScreen: env.secret,
            onConfirmed: () {},
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
