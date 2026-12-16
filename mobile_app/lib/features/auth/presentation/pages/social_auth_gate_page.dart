import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import '../../../../core/l10n/app_l10n.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../data/apple_clerk_session_token_requester.dart';
import '../../data/google_sign_in_gateway.dart';
import '../../../security/presentation/pages/password_recovery_page.dart';
import '../../../security/presentation/security_deps.dart';
import '../../data/google_clerk_session_token_requester.dart';
import '../controllers/mobile_auth_controller.dart';
import '../widgets/dev_login_sheet.dart';
import '../widgets/phone_otp_panel.dart';
import '../../data/secret_screen.dart';
import '../../../../core/services/external_link_service.dart';
import '../phone_v2/phone_password_flow_page.dart';
import 'figma_auth_methods.dart';

class SocialAuthGatePage extends StatefulWidget {
  const SocialAuthGatePage({super.key});

  @override
  State<SocialAuthGatePage> createState() => _SocialAuthGatePageState();
}

class _SocialAuthGatePageState extends State<SocialAuthGatePage> {
  final _googleRequester = NativeGoogleClerkSessionTokenRequester();
  final _appleRequester = NativeAppleClerkSessionTokenRequester();

  MobileAuthController get _auth => ServiceRegistry.mobileAuthController;

  @override
  void initState() {
    super.initState();
    // Public, account-independent flow switches decide whether the V2 entry
    // exists at all (no `phoneV2` block => hidden).
    if (_auth.canPhonePassword) _auth.loadPhoneV2Config();
  }

  Future<void> _signInWithGoogle() async {
    await _auth.loginWithClerk(
      providerName: 'Google',
      requestSessionToken: () async {
        try {
          return await _googleRequester.request(context);
        } on GoogleAuthCancelledException {
          throw const MobileAuthCancelledException();
        }
      },
    );
  }

  Future<void> _signInWithApple() async {
    await _auth.loginWithClerk(
      providerName: 'Apple',
      requestSessionToken: () async {
        try {
          return await _appleRequester.request(context);
        } on SignInWithAppleAuthorizationException catch (error) {
          if (error.code == AuthorizationErrorCode.canceled) {
            throw const MobileAuthCancelledException();
          }
          rethrow;
        }
      },
    );
  }

  /// OTP recovery page factory; null when the V2 repositories are absent
  /// (default builds), so the gateway keeps its honest dialog.
  Widget Function(BuildContext, String)? _recoveryBuilder() {
    final security = ServiceRegistry.accountSecurityRepository;
    final otp = ServiceRegistry.phoneOtpRepository;
    if (security == null || otp == null) return null;
    return (context, phone) {
      final google = NativeGoogleClerkSessionTokenRequester();
      return PasswordRecoveryPage(
        initialPhone: phone,
        deps: SecurityDeps(
          security: security,
          otp: otp,
          auth: _auth,
          secretScreen: PlatformSecretScreen(),
          config: _auth.phoneV2Config,
          consentVersion: AppEnvironment.privacyConsentVersion,
          clerkStepUps: [
            ClerkStepUp(label: 'Google', request: (ctx) => google.request(ctx)),
          ],
        ),
      );
    };
  }

  /// Plain-language reason why the user is back at the Gateway (V2 builds).
  String? _endReasonText(BuildContext context) {
    final l = AppL10n.of(context);
    switch (_auth.sessionEndReason) {
      case SessionEndReason.none:
        return null;
      case SessionEndReason.displaced:
        return l.t(
          'Номер подтвердил другой аккаунт, и этот вход завершён. Войдите по ключу аккаунта и паролю.',
          'Нөмірді басқа аккаунт растады, бұл кіру аяқталды. Аккаунт кілті мен құпиясөз арқылы кіріңіз.',
        );
      case SessionEndReason.expired:
        return l.t(
          'Вход завершён. Войдите снова.',
          'Кіру аяқталды. Қайта кіріңіз.',
        );
      case SessionEndReason.passwordChanged:
        return l.t(
          'Пароль изменён. Войдите с новым паролем.',
          'Құпиясөз өзгертілді. Жаңа құпиясөзбен кіріңіз.',
        );
      case SessionEndReason.reauthenticationRequired:
        return l.t(
          'Войдите снова, чтобы продолжить.',
          'Жалғастыру үшін қайта кіріңіз.',
        );
    }
  }

  void _openPhone() {
    final config = _auth.phoneV2Config;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PhonePasswordFlowPage(
        controller: _auth,
        consentVersion: AppEnvironment.privacyConsentVersion,
        secretScreen: PlatformSecretScreen(),
        recoveryPageBuilder: _recoveryBuilder(),
        initialStep: _auth.sessionDisplaced ||
                (!config.loginEnabled &&
                    !config.registrationEnabled &&
                    config.resumeEnabled)
            ? PhoneV2Step.resume
            : PhoneV2Step.phone,
        onPhoneOtp: _auth.canPhoneSignIn ? (phone) => _openOtp(phone) : null,
      ),
    ));
  }

  void _openOtp([String initialPhone = '']) {
    showPhoneOtpSheet(
      context,
      title: AppL10n.of(context).t('Вход по номеру', 'Нөмір арқылы кіру'),
      initialPhone: initialPhone,
      requestCode: (phone, locale) =>
          _auth.requestPhoneSignInCode(phone: phone, locale: locale),
      verifyCode: (challenge, code) => _auth.verifyPhoneSignIn(
        phone: challenge.phone,
        verificationId: challenge.verificationId,
        code: code,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _auth,
      builder: (context, _) {
        final phoneEnabled =
            _auth.canPhonePassword && _auth.phoneV2Config.anyFlowEnabled;
        return FigmaAuthMethods(
          kazakh: Localizations.localeOf(context).languageCode == 'kk',
          busy: _auth.isBusy,
          phone: phoneEnabled
              ? _openPhone
              : _auth.canPhoneSignIn
                  ? _openOtp
                  : null,
          google:
              AppEnvironment.hasGoogleSignInConfig ? _signInWithGoogle : null,
          apple: AppEnvironment.socialAuthEnabled &&
                  Theme.of(context).platform == TargetPlatform.iOS &&
                  AppEnvironment.appleSignInEnabled
              ? _signInWithApple
              : null,
          error: _auth.errorMessage ?? _endReasonText(context),
          footer: Wrap(
            alignment: WrapAlignment.center,
            children: [
              if (AppEnvironment.socialAuthEnabled &&
                  !AppEnvironment.hasClerkPublishableKey)
                const Text(
                    'Социальный вход пока не настроен для этого окружения.',
                    style: TextStyle(color: Colors.white)),
              if (AppEnvironment.termsUrl.trim().isNotEmpty)
                TextButton(
                  onPressed: () => ExternalLinkService.openUrl(
                      AppEnvironment.termsUrl.trim()),
                  child: Text(AppL10n.of(context)
                      .t('Условия использования', 'Пайдалану шарттары')),
                ),
              if (AppEnvironment.privacyPolicyUrl.trim().isNotEmpty)
                TextButton(
                  onPressed: () => ExternalLinkService.openUrl(
                      AppEnvironment.privacyPolicyUrl.trim()),
                  child: Text(AppL10n.of(context)
                      .t('Политика конфиденциальности', 'Құпиялылық саясаты')),
                ),
              if (AppEnvironment.hasDeleteAccountUrl)
                TextButton(
                  onPressed: () => ExternalLinkService.openUrl(
                      AppEnvironment.deleteAccountUrl.trim()),
                  child: Text(AppL10n.of(context)
                      .t('Удаление аккаунта', 'Аккаунтты жою')),
                ),
              if (kDebugMode && _auth.canDevLogin)
                TextButton(
                  onPressed: _auth.isBusy
                      ? null
                      : () => showDevLoginSheet(context, _auth),
                  child: const Text('Dev-вход (локально)'),
                ),
            ],
          ),
        );
      },
    );
  }
}
