import 'package:flutter/material.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/data/apple_clerk_session_token_requester.dart';
import '../../../auth/data/google_clerk_session_token_requester.dart';
import '../../../auth/data/secret_screen.dart';
import '../pages/security_center_page.dart';
import '../security_deps.dart';

/// The single entry into the Security Center, placed once in Profile. Absent
/// (zero size) unless the Auth V2 build flag is on and its repositories exist,
/// so a default build shows exactly what it showed before.
class SecurityCenterEntry extends StatefulWidget {
  const SecurityCenterEntry({super.key, this.deps});

  /// Tests inject a ready bundle; the app builds the real one on tap.
  final SecurityDeps? deps;

  static bool get available =>
      AppEnvironment.phonePasswordV2Enabled &&
      ServiceRegistry.accountSecurityRepository != null &&
      ServiceRegistry.phoneOtpRepository != null;

  static Future<void> open(BuildContext context, {SecurityDeps? deps}) async {
    if (deps == null && !available) return;
    final navigator = Navigator.of(context);
    final isIos = Theme.of(context).platform == TargetPlatform.iOS;
    final auth = deps?.auth ?? ServiceRegistry.mobileAuthController;
    if (deps == null) await auth.loadPhoneV2Config();
    if (!navigator.mounted) return;
    final google = NativeGoogleClerkSessionTokenRequester();
    final apple = NativeAppleClerkSessionTokenRequester();
    final built = deps ??
        SecurityDeps(
          security: ServiceRegistry.accountSecurityRepository!,
          otp: ServiceRegistry.phoneOtpRepository!,
          auth: auth,
          secretScreen: PlatformSecretScreen(),
          config: auth.phoneV2Config,
          consentVersion: AppEnvironment.privacyConsentVersion,
          signInMethods: ServiceRegistry.signInMethodsRepository,
          clerkStepUps: [
            if (AppEnvironment.hasGoogleSignInConfig)
              ClerkStepUp(
                  label: 'Google', request: (ctx) => google.request(ctx)),
            if (isIos &&
                AppEnvironment.appleSignInEnabled &&
                AppEnvironment.hasClerkPublishableKey)
              ClerkStepUp(label: 'Apple', request: (ctx) => apple.request(ctx)),
          ],
        );
    await navigator.push<void>(
      MaterialPageRoute(builder: (_) => SecurityCenterPage(deps: built)),
    );
  }

  @override
  State<SecurityCenterEntry> createState() => _SecurityCenterEntryState();
}

class _SecurityCenterEntryState extends State<SecurityCenterEntry> {
  SecurityDeps? get deps => widget.deps;

  @override
  void initState() {
    super.initState();
    (deps?.auth ?? ServiceRegistry.mobileAuthController)
        .refreshKeyUnconfirmed();
  }

  bool get _available => deps != null || SecurityCenterEntry.available;

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    final l = AppL10n.of(context);
    final auth = deps?.auth ?? ServiceRegistry.mobileAuthController;
    return ListenableBuilder(
      listenable: auth,
      builder: (context, _) => _tile(
        context,
        l,
        auth.keyUnconfirmed,
        phoneDeadlineText(l, auth.session?.authState, DateTime.now()),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    AppL10n l,
    bool keyUnconfirmed,
    String? deadline,
  ) {
    return ListTile(
      key: const ValueKey('profile-security-center'),
      contentPadding: EdgeInsets.zero,
      minTileHeight: 52,
      leading: const Icon(Icons.shield_outlined),
      title: Text(l.t('Безопасность аккаунта', 'Аккаунт қауіпсіздігі')),
      subtitle: keyUnconfirmed
          ? Text(
              key: const ValueKey('profile-key-unconfirmed'),
              l.t(
                'Вы не подтвердили сохранение ключа',
                'Кілтті сақтағаныңызды растамадыңыз',
              ),
            )
          : (deadline != null
              ? Text(
                  key: const ValueKey('profile-phone-deadline'),
                  l.t(
                    'Есть срок подтверждения номера',
                    'Нөмірді растау мерзімі бар',
                  ),
                )
              : null),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => SecurityCenterEntry.open(context, deps: deps),
    );
  }
}
