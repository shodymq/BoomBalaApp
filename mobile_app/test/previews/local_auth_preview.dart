import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/figma_auth_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/controllers/onboarding_controller.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/pages/onboarding_page.dart';

import 'local_auth_fixture.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  runApp(const _AuthPreview());
}

class _AuthPreview extends StatefulWidget {
  const _AuthPreview();

  @override
  State<_AuthPreview> createState() => _AuthPreviewState();
}

class _AuthPreviewState extends State<_AuthPreview> {
  final _navigator = GlobalKey<NavigatorState>();
  late final _auth = MobileAuthController(
    repository: LocalAuthRepository(),
    phonePasswordRepository: LocalPhoneRepository(),
    phonePasswordAllowed: () => true,
  );
  late final _onboarding = OnboardingController(
    authController: _auth,
    repository: LocalOnboardingRepository(),
  );

  void _openPhone() {
    _navigator.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => AnimatedBuilder(
          animation: Listenable.merge([_auth, _onboarding]),
          builder: (context, _) {
            if (_auth.isAuthenticated &&
                _onboarding.status == OnboardingStatus.required) {
              return OnboardingPage(
                controller: _onboarding,
                onSignOut: _auth.logout,
              );
            }
            if (_auth.isAuthenticated) {
              return const Scaffold(
                body: Center(child: Text('Загружаем локальный профиль…')),
              );
            }
            return PhonePasswordFlowPage(
              controller: _auth,
              consentVersion: 'local-preview',
              secretScreen: LocalSecretScreen(),
              initialPhone: previewPhone,
            );
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _onboarding.dispose();
    _auth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: _navigator,
        debugShowCheckedModeBanner: false,
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) =>
            SKTheme(colors: SKColorScheme.light(), dark: false, child: child!),
        home: FigmaAuthMethods(phone: _openPhone),
      );
}
