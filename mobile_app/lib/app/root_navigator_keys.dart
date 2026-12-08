import 'package:flutter/widgets.dart';

/// Navigator keys of the root gate: one per shell. The sign-in, onboarding
/// and main app shells must never share a key. A shared GlobalKey keeps the
/// previous shell's route stack across the MaterialApp swap. That is how a home
/// route rendered while /me was loading stayed on screen and new users skipped
/// onboarding and the privacy consent.
class RootNavigatorKeys {
  RootNavigatorKeys({required this.app});

  /// The main app navigator (used by notification deep links).
  final GlobalKey<NavigatorState> app;
  final GlobalKey<NavigatorState> unauthenticated =
      GlobalKey<NavigatorState>();
  final GlobalKey<NavigatorState> onboarding = GlobalKey<NavigatorState>();

  GlobalKey<NavigatorState> forState({
    required bool authenticated,
    required bool onboardingRequired,
  }) {
    if (!authenticated) {
      return unauthenticated;
    }
    return onboardingRequired ? onboarding : app;
  }
}
