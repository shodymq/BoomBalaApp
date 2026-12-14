import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import '../../../../core/l10n/app_l10n.dart';
import 'package:flutter/services.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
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

  /// Terms / privacy links, only for URLs this build really has.
  Widget _legalLinks(BuildContext context) {
    final l = AppL10n.of(context);
    final links = <(String, String, String)>[
      if (AppEnvironment.termsUrl.trim().isNotEmpty)
        (
          'legal-terms',
          l.t('Условия использования', 'Пайдалану шарттары'),
          AppEnvironment.termsUrl.trim(),
        ),
      if (AppEnvironment.privacyPolicyUrl.trim().isNotEmpty)
        (
          'legal-privacy',
          l.t('Политика конфиденциальности', 'Құпиялылық саясаты'),
          AppEnvironment.privacyPolicyUrl.trim(),
        ),
      if (AppEnvironment.hasDeleteAccountUrl)
        (
          'legal-delete-account',
          l.t('Удаление аккаунта', 'Аккаунтты жою'),
          AppEnvironment.deleteAccountUrl.trim(),
        ),
    ];
    if (links.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: SK.s3),
      child: Wrap(
        spacing: SK.s3,
        children: [
          for (final (key, label, url) in links)
            TextButton(
              key: ValueKey(key),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, SKSpacing.tapTarget),
              ),
              onPressed: () => ExternalLinkService.openUrl(url),
              child: Text(label),
            ),
        ],
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _auth,
      builder: (context, _) {
        final colors = SKTheme.of(context).colors;
        final loading = _auth.isBusy;
        // The hero gives way to content as the user's text size grows.
        final textScale = MediaQuery.textScalerOf(
          context,
        ).scale(1).clamp(1.0, 1.8);
        final slabHeight =
            (MediaQuery.sizeOf(context).height * 0.46 / textScale).clamp(
          200.0,
          460.0,
        );
        return AnnotatedRegion<SystemUiOverlayStyle>(
          // Light status-bar content over the violet slab.
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
            backgroundColor: colors.bg,
            body: Column(
              children: [
                // Violet stage with the mascot, same composition as the site hero.
                Stack(
                  children: [
                    BBHeroSlab(height: slabHeight),
                    const SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(SK.s5, SK.s3, SK.s5, 0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.all(Radius.circular(18)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: BBLogo(height: 32),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: SafeArea(
                    top: false,
                    child: LayoutBuilder(
                      builder: (context, box) => SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(
                          SK.s5,
                          SK.s5,
                          SK.s5,
                          SK.s5,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: box.maxHeight - SK.s5 * 2,
                          ),
                          child: IntrinsicHeight(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MediaQuery(
                                  data: MediaQuery.of(context).copyWith(
                                    textScaler: MediaQuery.textScalerOf(
                                      context,
                                    ).clamp(maxScaleFactor: 1.25),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        AppL10n.of(context).t(
                                          'Место, где\nначинается',
                                          'Мұнда\nбасталады',
                                        ),
                                        style: SKTextStyles.d2.copyWith(
                                          color: SKColors.grape800,
                                        ),
                                      ),
                                      BBUnderline(
                                        child: Text(
                                          'BOOM.',
                                          style: SKTextStyles.d2.copyWith(
                                            color: SKColors.grape600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: SK.s4),
                                Text(
                                  AppL10n.of(context).t(
                                    'Войдите, чтобы открыть семейный аккаунт и билеты.',
                                    'Отбасылық аккаунт пен билеттерді ашу үшін кіріңіз.',
                                  ),
                                  style: SKTextStyles.bodyL.copyWith(
                                    color: colors.textSecondary,
                                  ),
                                ),
                                const Spacer(),
                                const SizedBox(height: SK.s5),
                                // Google only where the build is really configured
                                // for it; no decorative, unconnected buttons.
                                if (AppEnvironment.hasGoogleSignInConfig)
                                  PrimaryButton(
                                    key: const ValueKey('sign-in-google'),
                                    label: AppL10n.of(context).t(
                                      'Продолжить с Google',
                                      'Google-мен жалғастыру',
                                    ),
                                    onPressed:
                                        loading ? null : _signInWithGoogle,
                                    icon: Icons.account_circle_outlined,
                                  ),
                                if (AppEnvironment.socialAuthEnabled &&
                                    Theme.of(context).platform ==
                                        TargetPlatform.iOS &&
                                    AppEnvironment.appleSignInEnabled) ...[
                                  const SizedBox(height: SK.s3),
                                  // Apple-styled button (HIG): real Apple
                                  // logo, same size and weight as Google.
                                  SignInWithAppleButton(
                                    key: const ValueKey('sign-in-apple'),
                                    text: AppL10n.of(
                                      context,
                                    ).t('Продолжить с Apple', 'Apple-мен кіру'),
                                    height: SKSpacing.tapTarget,
                                    style: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? SignInWithAppleButtonStyle.white
                                        : SignInWithAppleButtonStyle.black,
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(SKRadius.pill),
                                    ),
                                    onPressed:
                                        loading ? null : _signInWithApple,
                                  ),
                                ],
                                // WhatsApp code sign-in: opt-in per build, secondary to
                                // Google/Apple, which stay fully independent of it.
                                if (_auth.canPhoneSignIn) ...[
                                  const SizedBox(height: SK.s3),
                                  BBPillButton(
                                    key: const ValueKey('phone-signin-open'),
                                    label: AppL10n.of(context).t(
                                      'Войти по номеру (WhatsApp)',
                                      'Нөмір арқылы кіру (WhatsApp)',
                                    ),
                                    icon: Icons.chat_outlined,
                                    variant: BBButtonVariant.outline,
                                    onPressed: loading
                                        ? null
                                        : () => showPhoneOtpSheet(
                                              context,
                                              title: AppL10n.of(context).t(
                                                'Вход по номеру',
                                                'Нөмір арқылы кіру',
                                              ),
                                              requestCode: (phone, locale) =>
                                                  _auth.requestPhoneSignInCode(
                                                phone: phone,
                                                locale: locale,
                                              ),
                                              verifyCode: (challenge, code) =>
                                                  _auth.verifyPhoneSignIn(
                                                phone: challenge.phone,
                                                verificationId:
                                                    challenge.verificationId,
                                                code: code,
                                              ),
                                            ),
                                  ),
                                ],
                                // Auth V2 phone + password: entry exists only behind
                                // MOBILE_PHONE_PASSWORD_V2_ENABLED. The Welcome
                                // redesign is a separate change.
                                if (_auth.canPhonePassword &&
                                    _auth.phoneV2Config.anyFlowEnabled) ...[
                                  if (_endReasonText(context) != null) ...[
                                    const SizedBox(height: SK.s3),
                                    Text(
                                      _endReasonText(context)!,
                                      key: const ValueKey('session-displaced'),
                                      style: SKTextStyles.body.copyWith(
                                        color: colors.danger,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: SK.s3),
                                  BBPillButton(
                                    key: const ValueKey('phone-password-open'),
                                    label: AppL10n.of(context).t(
                                      'Войти по номеру и паролю',
                                      'Нөмір мен құпиясөз арқылы кіру',
                                    ),
                                    icon: Icons.phone_outlined,
                                    variant: BBButtonVariant.outline,
                                    onPressed: loading
                                        ? null
                                        : () => Navigator.of(context).push(
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    PhonePasswordFlowPage(
                                                  controller: _auth,
                                                  consentVersion: AppEnvironment
                                                      .privacyConsentVersion,
                                                  secretScreen:
                                                      PlatformSecretScreen(),
                                                  recoveryPageBuilder:
                                                      _recoveryBuilder(),
                                                  initialStep:
                                                      _auth.sessionDisplaced
                                                          ? PhoneV2Step.resume
                                                          : PhoneV2Step.phone,
                                                ),
                                              ),
                                            ),
                                  ),
                                ],
                                _legalLinks(context),
                                // Debug builds only (tree-shaken in release) and only
                                // with an explicit local-dev client configuration.
                                if (kDebugMode && _auth.canDevLogin) ...[
                                  const SizedBox(height: SK.s2),
                                  Center(
                                    child: TextButton(
                                      key: const ValueKey('dev-login-open'),
                                      onPressed: loading
                                          ? null
                                          : () => showDevLoginSheet(
                                                context,
                                                _auth,
                                              ),
                                      child: const Text('Dev-вход (локально)'),
                                    ),
                                  ),
                                ],
                                if (_auth.errorMessage != null) ...[
                                  const SizedBox(height: SK.s4),
                                  Text(
                                    _auth.errorMessage!,
                                    style: SKTextStyles.body.copyWith(
                                      color: colors.danger,
                                    ),
                                  ),
                                ],
                                if (AppEnvironment.socialAuthEnabled &&
                                    !AppEnvironment.hasClerkPublishableKey) ...[
                                  const SizedBox(height: SK.s4),
                                  Text(
                                    'Социальный вход пока не настроен для этого окружения.',
                                    style: SKTextStyles.small.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
