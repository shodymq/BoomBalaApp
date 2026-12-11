import 'package:flutter/widgets.dart';

import '../../auth/data/secret_screen.dart';
import '../../auth/domain/phone_password_auth.dart';
import '../../auth/presentation/controllers/mobile_auth_controller.dart';
import '../../auth/domain/sign_in_methods.dart';
import '../domain/account_security.dart';

/// A fresh provider (Clerk) sign-in the user can use as step-up instead of a
/// password (Google/Apple accounts).
class ClerkStepUp {
  const ClerkStepUp({required this.label, required this.request, this.method});
  final String label;

  /// 'google' | 'apple'; defaults to the lower-cased label.
  final String? method;
  String get methodId => method ?? label.toLowerCase();
  final Future<String> Function(BuildContext context) request;
}

/// Everything the Security Center pages need, passed explicitly so the screens
/// stay thin and tests can inject fakes. The real bundle is built in exactly
/// one place (the Profile entry).
class SecurityDeps {
  const SecurityDeps({
    required this.security,
    required this.otp,
    required this.auth,
    required this.secretScreen,
    required this.config,
    required this.consentVersion,
    this.clerkStepUps = const [],
    this.signInMethods,
    this.now,
  });

  final AccountSecurityRepository security;
  final PhoneOtpRepository otp;
  final MobileAuthController auth;
  final SecretScreen secretScreen;
  final PhoneV2Config config;
  final String consentVersion;
  final List<ClerkStepUp> clerkStepUps;

  /// Link/unlink Google or Apple. Null hides the controls.
  final SignInMethodsRepository? signInMethods;
  final DateTime Function()? now;
}
