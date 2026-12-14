import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/root_navigator_keys.dart';

/// Mirrors the root gate in app.dart: the authenticated MaterialApp is keyed
/// by the onboarding state and takes its navigator key from RootNavigatorKeys.
class _RootGateHarness extends StatelessWidget {
  const _RootGateHarness(
      {required this.keys, required this.onboardingRequired});

  final RootNavigatorKeys keys;
  final ValueNotifier<bool> onboardingRequired;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: onboardingRequired,
        builder: (context, required, _) => MaterialApp(
          key: ValueKey('authenticated-app-$required'),
          navigatorKey: keys.forState(
            authenticated: true,
            onboardingRequired: required,
          ),
          home: required ? const Text('ONBOARDING') : null,
          initialRoute: required ? null : '/',
          onGenerateRoute: (_) =>
              MaterialPageRoute<void>(builder: (_) => const Text('HOME')),
        ),
      );
}

void main() {
  test('each shell gets its own navigator key', () {
    final app = GlobalKey<NavigatorState>();
    final keys = RootNavigatorKeys(app: app);
    final signIn =
        keys.forState(authenticated: false, onboardingRequired: false);
    final onboarding =
        keys.forState(authenticated: true, onboardingRequired: true);
    final main = keys.forState(authenticated: true, onboardingRequired: false);

    expect(main, same(app));
    expect({signIn, onboarding, main}, hasLength(3));
  });

  testWidgets(
      'home rendered while the profile was loading does not hide onboarding',
      (tester) async {
    final onboardingRequired = ValueNotifier(false);
    await tester.pumpWidget(_RootGateHarness(
      keys: RootNavigatorKeys(app: GlobalKey<NavigatorState>()),
      onboardingRequired: onboardingRequired,
    ));
    await tester.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);

    // /me answers "onboarding not completed" for a brand-new account.
    onboardingRequired.value = true;
    await tester.pumpAndSettle();

    expect(find.text('ONBOARDING'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
  });
}
