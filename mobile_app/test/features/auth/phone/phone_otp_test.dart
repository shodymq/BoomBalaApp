import 'package:flutter/material.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/account_deletion/domain/account_deletion_repository.dart';
import 'package:star_kids_mobile/features/account_deletion/presentation/account_deletion_page.dart';
import 'package:star_kids_mobile/features/auth/domain/kz_phone.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/otp_challenge.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/widgets/phone_otp_panel.dart';

import '../../../helpers/test_app_harness.dart';

OtpChallenge _challenge(String phone, {int resend = 60}) => OtpChallenge(
      phone: phone,
      verificationId: 'wa_1',
      expiresIn: const Duration(minutes: 5),
      requestedAt: DateTime.now(),
      resendAfter: Duration(seconds: resend),
    );

MobileAuthSession _session() => MobileAuthSession(
      user: null,
      phone: '+77011234567',
      accessToken: 'a',
      refreshToken: 'r',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    );

class _PhoneRepo extends Fake
    implements MobileAuthRepository, PhoneSignInRepository {
  PhoneAuthException? failVerify;
  @override
  Future<OtpChallenge> requestPhoneSignInCode(
          {required String phone, required String locale}) async =>
      _challenge(phone);
  @override
  Future<Result<MobileAuthSession>> verifyPhoneSignIn(
      {required String phone,
      required String verificationId,
      required String code}) async {
    if (failVerify != null) throw failVerify!;
    return Success(_session());
  }
}

class _Plain extends Fake implements MobileAuthRepository {}

void main() {
  group('normalizeKzMobile (mirror of the backend rules)', () {
    test('accepts common formats', () {
      for (final raw in [
        '+7 701 123 45 67',
        '8 (701) 123-45-67',
        '87011234567',
        '77011234567',
        '7011234567'
      ]) {
        expect(normalizeKzMobile(raw), '+77011234567', reason: raw);
      }
    });
    test('rejects foreign, landline and malformed numbers', () {
      for (final raw in [
        '+79161234567',
        '+380501234567',
        '+77272123456',
        '+7701123456',
        '',
        'abc',
        '+77991234567',
        '+7 701 123 45 6a'
      ]) {
        expect(normalizeKzMobile(raw), isNull, reason: raw);
      }
    });
  });

  group('feature flag', () {
    tearDown(() => AppEnvironment.whatsappOtpTestOverride = null);

    test('off by default everywhere', () {
      expect(AppEnvironment.whatsappOtpEnabled, isFalse);
      final c = MobileAuthController(repository: _PhoneRepo());
      expect(c.canPhoneSignIn, isFalse);
    });

    test('needs both the build flag and a capable repository', () {
      AppEnvironment.whatsappOtpTestOverride = true;
      expect(
          MobileAuthController(
                  repository: _PhoneRepo(),
                  phoneSignInAllowed: () => AppEnvironment.whatsappOtpEnabled)
              .canPhoneSignIn,
          isTrue);
      expect(
          MobileAuthController(
              repository: _Plain(),
              phoneSignInAllowed: () => true).canPhoneSignIn,
          isFalse);
    });

    test('a disabled controller refuses without touching the network', () {
      final c = MobileAuthController(repository: _PhoneRepo());
      expect(
          () => c.requestPhoneSignInCode(phone: '+77011234567', locale: 'ru'),
          throwsA(isA<PhoneAuthException>()));
    });

    test(
        'verified code becomes a normal session; failures keep the user signed out',
        () async {
      final repo = _PhoneRepo();
      final c = MobileAuthController(
          repository: repo, phoneSignInAllowed: () => true);
      repo.failVerify = const PhoneAuthException('invalid_otp');
      await expectLater(
          c.verifyPhoneSignIn(
              phone: '+77011234567', verificationId: 'v', code: '123456'),
          throwsA(isA<PhoneAuthException>()));
      expect(c.isAuthenticated, isFalse);
      repo.failVerify = null;
      await c.verifyPhoneSignIn(
          phone: '+77011234567', verificationId: 'v', code: '123456');
      expect(c.isAuthenticated, isTrue);
      expect(c.status, MobileAuthStatus.authenticated);
    });
  });

  group('PhoneOtpPanel', () {
    Future<void> pump(WidgetTester tester,
        {required Future<OtpChallenge> Function(String, String) request,
        required Future<void> Function(OtpChallenge, String) verify,
        Locale locale = const Locale('ru'),
        bool askPhone = true,
        VoidCallback? done}) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildTestApp(
        locale: locale,
        child: Scaffold(
            body: SingleChildScrollView(
                child: PhoneOtpPanel(
                    askPhone: askPhone,
                    requestCode: request,
                    verifyCode: verify,
                    onDone: done ?? () {}))),
      ));
      await tester.pump();
    }

    testWidgets('invalid number is rejected locally and nothing is requested',
        (tester) async {
      var requested = 0;
      await pump(tester, request: (p, l) async {
        requested++;
        return _challenge(p);
      }, verify: (c, code) async {});
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-phone')), '+7 916 123 45 67');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      expect(requested, 0);
      expect(find.byKey(const ValueKey('phone-otp-error')), findsOneWidget);
    });

    testWidgets(
        'valid number sends normalized phone and locale, then asks for the code',
        (tester) async {
      String? sentPhone, sentLocale;
      await pump(tester, locale: const Locale('kk'), request: (p, l) async {
        sentPhone = p;
        sentLocale = l;
        return _challenge(p);
      }, verify: (c, code) async {});
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-phone')), '8 701 123 45 67');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      await tester.pump();
      expect((sentPhone, sentLocale), ('+77011234567', 'kk'));
      expect(find.byKey(const ValueKey('phone-otp-code')), findsOneWidget);
      expect(find.textContaining('WhatsApp-тағы'), findsWidgets);
    });

    testWidgets('resend is disabled during the cooldown', (tester) async {
      await pump(tester,
          request: (p, l) async => _challenge(p, resend: 30),
          verify: (c, code) async {});
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-phone')), '+77011234567');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      await tester.pump();
      final resend = tester
          .widget<TextButton>(find.byKey(const ValueKey('phone-otp-resend')));
      expect(resend.onPressed, isNull);
      await tester.pump(const Duration(seconds: 31));
      expect(
          tester
              .widget<TextButton>(
                  find.byKey(const ValueKey('phone-otp-resend')))
              .onPressed,
          isNotNull);
    });

    testWidgets(
        'wrong code shows a localized error and stays on the code step; right code completes',
        (tester) async {
      var done = false;
      var attempts = 0;
      await pump(tester,
          done: () => done = true,
          request: (p, l) async => _challenge(p),
          verify: (c, code) async {
            attempts++;
            if (code != '123456') throw const PhoneAuthException('invalid_otp');
          });
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-phone')), '+77011234567');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      await tester.pump();
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-code')), '000000');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Неверный или просроченный код.'), findsOneWidget);
      expect(done, isFalse);
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-code')), '123456');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      await tester.pump();
      expect((done, attempts), (true, 2));
    });

    testWidgets('non-6-digit code never reaches the server', (tester) async {
      var attempts = 0;
      await pump(tester,
          request: (p, l) async => _challenge(p),
          verify: (c, code) async {
            attempts++;
          });
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-phone')), '+77011234567');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      await tester.pump();
      await tester.enterText(
          find.byKey(const ValueKey('phone-otp-code')), '12ab');
      await tester.tap(find.byKey(const ValueKey('phone-otp-submit')));
      await tester.pump();
      expect(attempts, 0);
    });

    testWidgets(
        're-authentication variant requests the code by itself (no phone entry)',
        (tester) async {
      var requested = 0;
      await pump(tester, askPhone: false, request: (p, l) async {
        requested++;
        expect(p, '');
        return _challenge('+77011234567');
      }, verify: (c, code) async {});
      await tester.pump();
      await tester.pump();
      expect(requested, 1);
      expect(find.byKey(const ValueKey('phone-otp-phone')), findsNothing);
      expect(find.byKey(const ValueKey('phone-otp-code')), findsOneWidget);
    });
  });

  group('Account deletion re-authentication choices', () {
    Future<void> pump(WidgetTester tester,
        {required bool phone, required bool provider}) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildTestApp(
        child: AccountDeletionPage(
          repository: _DelRepo(),
          requestGoogleToken: (_) async => 'tok',
          requestAppleToken: (_) async => 'tok',
          appleAvailable: false,
          hasPhoneIdentity: phone,
          hasProviderIdentity: provider,
        ),
      ));
      await tester.pump();
      final request = find.byKey(const ValueKey('deletion-intro-request'));
      await tester.ensureVisible(request);
      await tester.tap(request);
      await tester.pump();
    }

    testWidgets('phone-only account sees only the WhatsApp code option',
        (tester) async {
      await pump(tester, phone: true, provider: false);
      expect(find.byKey(const ValueKey('deletion-phone')), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-google')), findsNothing);
    });

    testWidgets(
        'Google account keeps Google and does not show the phone option',
        (tester) async {
      await pump(tester, phone: false, provider: true);
      expect(find.byKey(const ValueKey('deletion-google')), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-phone')), findsNothing);
    });

    testWidgets('linked account can use either', (tester) async {
      await pump(tester, phone: true, provider: true);
      expect(find.byKey(const ValueKey('deletion-phone')), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-google')), findsOneWidget);
    });
  });
}

class _DelRepo implements AccountDeletionRepository {
  @override
  Future<void> completeLocalCleanup() async {}
  @override
  Future<AccountDeletionOutcome> deleteAccount(String t,
          {String? appleAuthorizationCode}) async =>
      const AccountDeletionOutcome(identityDeletionPending: false);
  @override
  Future<AccountDeletionOutcome> deleteAccountWithPhoneCode(
          {required String verificationId, required String code}) async =>
      const AccountDeletionOutcome(identityDeletionPending: false);
  @override
  Future<AccountDeletionOutcome> deleteAccountWithPassword(
          ReauthProof proof) async =>
      const AccountDeletionOutcome(identityDeletionPending: false);
}
