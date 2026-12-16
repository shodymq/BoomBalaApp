import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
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
    ),
  ));
  await tester.pump();
  await tester.pump();
}

Future<void> _acceptCreate(WidgetTester tester) async {
  await tester.enterText(find.byKey(const ValueKey('v2-last-name')), 'Тестов');
  await tester.enterText(find.byKey(const ValueKey('v2-first-name')), 'Тест');
  for (final k in [
    'v2-patronymic-absent',
    'v2-adult',
    'v2-consent',
    'v2-terms',
  ]) {
    await tester.ensureVisible(find.byKey(ValueKey(k)));
    await tester.tap(find.byKey(ValueKey(k)));
    await tester.pump();
  }
  await tester.ensureVisible(find.byKey(const ValueKey('v2-create-submit')));
}

void main() {
  group('Legal 2.3 registration wire', () {
    // Exact contract (issue #11 comment 7749128705; backend
    // adult_consent.py AdultActions): strict keys, patronymic null + absent
    // flag, three literal-true acceptances, ru|kk locale, document versions.
    const wireKeys = {
      'givenName',
      'familyName',
      'patronymic',
      'patronymicAbsent',
      'adultConfirmed',
      'consentAccepted',
      'termsAccepted',
      'consentLocale',
      'termsVersion',
    };

    testWidgets('age gate comes before phone entry and gates Continue',
        (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.age);
      expect(find.byKey(const ValueKey('v2-phone')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('v2-age-continue')));
      await tester.pump();
      expect(find.byKey(const ValueKey('v2-phone')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('v2-age-gate')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-age-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-phone')), findsOneWidget);
      expect(env.repo.calls, 0, reason: 'nothing sent before submit');
    });

    testWidgets('no patronymic: null + patronymicAbsent true', (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.create, phone: '+77011234567');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await _acceptCreate(tester);
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pumpAndSettle();
      final body = env.repo.lastExtras!;
      expect(body.keys.toSet(), wireKeys);
      expect(body['givenName'], 'Тест');
      expect(body['familyName'], 'Тестов');
      expect(body['patronymic'], isNull);
      expect(body.containsKey('patronymic'), isTrue,
          reason: 'explicit null, not omitted');
      expect(body['patronymicAbsent'], isTrue);
      expect(body['adultConfirmed'], isTrue);
      expect(body['consentAccepted'], isTrue);
      expect(body['termsAccepted'], isTrue);
      expect(body['consentLocale'], 'ru');
      expect(env.repo.lastConsentVersion, 'v1-test');
    });

    testWidgets('with patronymic: text + absent false; kk locale',
        (tester) async {
      final env = _Env();
      await _pump(tester, env,
          step: PhoneV2Step.create,
          phone: '+77011234567',
          locale: const Locale('kk'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.enterText(find.byKey(const ValueKey('v2-last-name')), 'А');
      await tester.enterText(find.byKey(const ValueKey('v2-first-name')), 'Б');
      await tester.enterText(
          find.byKey(const ValueKey('v2-patronymic')), 'Ивановна');
      for (final k in ['v2-adult', 'v2-consent', 'v2-terms']) {
        await tester.ensureVisible(find.byKey(ValueKey(k)));
        await tester.tap(find.byKey(ValueKey(k)));
        await tester.pump();
      }
      await tester
          .ensureVisible(find.byKey(const ValueKey('v2-create-submit')));
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pumpAndSettle();
      final body = env.repo.lastExtras!;
      expect(body.keys.toSet(), wireKeys);
      expect(body['patronymic'], 'Ивановна');
      expect(body['patronymicAbsent'], isFalse);
      expect(body['consentLocale'], 'kk');
    });

    testWidgets('patronymic required unless explicitly absent', (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.create, phone: '+77011234567');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.enterText(find.byKey(const ValueKey('v2-last-name')), 'А');
      await tester.enterText(find.byKey(const ValueKey('v2-first-name')), 'Б');
      for (final k in ['v2-adult', 'v2-consent', 'v2-terms']) {
        await tester.ensureVisible(find.byKey(ValueKey(k)));
        await tester.tap(find.byKey(ValueKey(k)));
        await tester.pump();
      }
      await tester
          .ensureVisible(find.byKey(const ValueKey('v2-create-submit')));
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pump();
      expect(env.repo.calls, 0);
    });

    testWidgets('409 consent_outdated clears Consent A and Terms',
        (tester) async {
      final env = _Env();
      env.repo.registerFailOnce =
          const PhonePasswordException('consent_outdated', statusCode: 409);
      await _pump(tester, env, step: PhoneV2Step.create, phone: '+77011234567');
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await _acceptCreate(tester);
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pumpAndSettle();
      expect(env.controller.isAuthenticated, isFalse);
      expect(
          find.byKey(const ValueKey('v2-documents-outdated')), findsOneWidget);
      bool checked(String k) =>
          tester.widget<Checkbox>(find.byKey(ValueKey(k))).value ?? false;
      expect(checked('v2-consent'), isFalse);
      expect(checked('v2-terms'), isFalse);
      // Accepting again re-enables submit and the retry succeeds.
      for (final k in ['v2-consent', 'v2-terms']) {
        await tester.ensureVisible(find.byKey(ValueKey(k)));
        await tester.tap(find.byKey(ValueKey(k)));
        await tester.pump();
      }
      await tester
          .ensureVisible(find.byKey(const ValueKey('v2-create-submit')));
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pumpAndSettle();
      expect(env.repo.log.where((e) => e.startsWith('register:')).length, 2);
    });
  });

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
      expect(find.byKey(const ValueKey('v2-gateway-phone')), findsNothing,
          reason: 'incomplete number must not proceed');

      await tester.enterText(
          find.byKey(const ValueKey('v2-phone')), '77011234567');
      await tester.pump();
      expect(find.text('+7 (701) 123-45-67'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-gateway-phone')), findsOneWidget);
    });

    testWidgets('no network call happens on phone entry', (tester) async {
      final env = _Env();
      await _pump(tester, env, phone: '+77011234567');
      await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
      await tester.pumpAndSettle();
      expect(env.repo.calls, 0);
    });
  });

  group('password gateway', () {
    testWidgets('all flows on: four actions plus change number',
        (tester) async {
      await _pump(tester, _Env(),
          step: PhoneV2Step.gateway, phone: '+77011234567');
      await tester.pumpAndSettle();
      for (final k in [
        'v2-gateway-signin',
        'v2-gateway-create',
        'v2-gateway-forgot',
        'v2-gateway-resume',
        'v2-change-phone',
      ]) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Войти'), findsOneWidget);
      expect(find.text('Создать аккаунт'), findsOneWidget);
      expect(find.text('Не помню пароль'), findsOneWidget);
      expect(find.text('Изменить номер'), findsOneWidget);
      expect(find.text('Войти по ключу аккаунта'), findsOneWidget);
    });

    testWidgets('rollback: registration closed hides only Create',
        (tester) async {
      await _pump(
        tester,
        _Env(
            config:
                const PhoneV2Config(loginEnabled: true, resumeEnabled: true)),
        step: PhoneV2Step.gateway,
        phone: '+77011234567',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-gateway-create')), findsNothing);
      expect(find.byKey(const ValueKey('v2-gateway-signin')), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-gateway-forgot')), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-gateway-resume')), findsOneWidget);
    });

    testWidgets('config unavailable: neutral message + retry, no actions',
        (tester) async {
      final env = _Env();
      env.repo.failWith = const PhonePasswordException('network');
      await _pump(tester, env,
          step: PhoneV2Step.gateway, phone: '+77011234567');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-config-retry')), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-gateway-signin')), findsNothing);
      env.repo.failWith = null;
      await tester.tap(find.byKey(const ValueKey('v2-config-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-gateway-signin')), findsOneWidget);
    });

    testWidgets('no phoneV2 block (older backend): no actions, neutral text',
        (tester) async {
      final env = _Env(config: PhoneV2Config.disabled);
      await _pump(tester, env,
          step: PhoneV2Step.gateway, phone: '+77011234567');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-gateway-signin')), findsNothing);
      expect(find.byKey(const ValueKey('v2-gateway-create')), findsNothing);
      expect(find.byKey(const ValueKey('v2-config-retry')), findsOneWidget);
    });

    for (final locale in const [Locale('ru'), Locale('kk')]) {
      for (final cfg in <String, PhoneV2Config>{
        'no phoneV2 block': PhoneV2Config.disabled,
        'login only, no recovery/otpTransports':
            const PhoneV2Config(loginEnabled: true, resumeEnabled: true),
      }.entries) {
        testWidgets(
            'Option A: recovery info never mentions Google/Apple (${locale.languageCode}, ${cfg.key})',
            (tester) async {
          AppEnvironment.socialAuthTestOverride = false;
          addTearDown(() => AppEnvironment.socialAuthTestOverride = null);
          final env = _Env(config: cfg.value);
          await _pump(tester, env,
              step: PhoneV2Step.gateway,
              phone: '+77011234567',
              locale: locale,
              size: const Size(320, 640),
              textScale: 1.5);
          await tester.pumpAndSettle();
          final forgot = find.byKey(const ValueKey('v2-gateway-forgot'));
          await tester.ensureVisible(forgot);
          await tester.tap(forgot);
          await tester.pumpAndSettle();
          final text = tester
              .widget<Text>(find.byKey(const ValueKey('v2-recovery-info')))
              .data!;
          expect(text, isNot(contains('Google')));
          expect(text, isNot(contains('Apple')));
          expect(tester.takeException(), isNull);
        });
        testWidgets(
            'no-OTP: forgot is always there and honest (${locale.languageCode}, ${cfg.key})',
            (tester) async {
          AppEnvironment.socialAuthTestOverride = true;
          addTearDown(() => AppEnvironment.socialAuthTestOverride = null);
          final env = _Env(config: cfg.value);
          await _pump(tester, env,
              step: PhoneV2Step.gateway,
              phone: '+77011234567',
              locale: locale,
              size: const Size(320, 640),
              textScale: 1.5);
          await tester.pumpAndSettle();
          final forgot = find.byKey(const ValueKey('v2-gateway-forgot'));
          expect(forgot, findsOneWidget);
          await tester.ensureVisible(forgot);
          await tester.tap(forgot);
          await tester.pumpAndSettle();
          final text = tester
              .widget<Text>(find.byKey(const ValueKey('v2-recovery-info')))
              .data!;
          final ru = locale.languageCode == 'ru';
          expect(
              text,
              contains(ru
                  ? 'Восстановление пароля по телефону сейчас недоступно.'
                  : 'Телефон арқылы құпиясөзді қалпына келтіру қазір қолжетімсіз.'));
          expect(
              text, contains(ru ? 'Google или Apple' : 'Google немесе Apple'));
          expect(text, isNot(contains('SMS')));
          expect(text, isNot(contains('WhatsApp')));
          expect(text.toLowerCase(), isNot(contains('поддержк')));
          expect(env.repo.log, isEmpty, reason: 'no OTP / recovery request');
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('start has no blocking confirmation screen; no SMS/bonus talk',
        (tester) async {
      for (final locale in const [Locale('ru'), Locale('kk')]) {
        for (final step in [PhoneV2Step.phone, PhoneV2Step.create]) {
          final env = _Env();
          await _pump(tester, env,
              step: step, phone: '+77011234567', locale: locale);
          await tester.pumpAndSettle();
          final all = tester
              .widgetList<Text>(find.byType(Text))
              .map((t) => t.data ?? '')
              .join(' ')
              .toLowerCase();
          for (final bad in [
            'sms',
            'whatsapp',
            'бонус',
            'бонус',
            'подтверждённый',
            'растал'
          ]) {
            expect(all.contains(bad), isFalse, reason: '$bad in ${step.name}');
          }
          expect(find.byKey(const ValueKey('v2-key-text')), findsNothing);
          expect(env.repo.log, isEmpty);
          expect(env.controller.isAuthenticated, isFalse);
        }
      }
    });

    testWidgets('Forgot password only informs (recovery is a later change)',
        (tester) async {
      final env = _Env();
      await _pump(tester, env,
          step: PhoneV2Step.gateway, phone: '+77011234567');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('v2-gateway-forgot')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(env.repo.calls, 0);
    });
  });

  group('enter password', () {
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

    testWidgets(
        'a failed sign-in keeps a neutral "sign in with account key" link',
        (tester) async {
      final env = _Env();
      await _pump(tester, env, step: PhoneV2Step.signIn, phone: '+77011234567');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-signin-use-key')), findsNothing);
      env.repo.failWith = const PhonePasswordException('invalid_credentials');
      await tester.enterText(find.byKey(const ValueKey('v2-password')), _pw);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Неверный номер или пароль.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-signin-use-key')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-handle')), findsOneWidget);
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
      await tester
          .ensureVisible(find.byKey(const ValueKey('v2-create-submit')));
      await tester.tap(find.byKey(const ValueKey('v2-create-submit')));
      await tester.pump();
      expect(env.repo.calls, 0, reason: 'consent missing');

      final field = tester.widget<TextField>(find.descendant(
          of: find.byKey(const ValueKey('v2-password')),
          matching: find.byType(TextField)));
      expect(field.autofillHints, contains(AutofillHints.newPassword));

      await _acceptCreate(tester);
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
      await _acceptCreate(tester);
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
              'v2-gateway-signin',
              'v2-gateway-create',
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
