import 'dart:async';

import 'package:clerk_flutter/clerk_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:star_kids_mobile/core/design_system/widgets/bb_brand.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/bootstrap/star_kids_bootstrap_app.dart';
import 'package:star_kids_mobile/app/app.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // These tests cover the kept social sign-in code (a later release).
    AppEnvironment.socialAuthTestOverride = true;
    AppEnvironment.googleConfiguredTestOverride = true;
    addTearDown(() {
      AppEnvironment.googleConfiguredTestOverride = null;
      AppEnvironment.socialAuthTestOverride = null;
    });
    await ServiceRegistry.mobileAuthController.logout();
  });

  testWidgets('Welcome: no Google config => no Google button, no dead buttons',
      (tester) async {
    AppEnvironment.googleConfiguredTestOverride = false;
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const StarKidsApp());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sign-in-google')), findsNothing);
    expect(find.byKey(const ValueKey('phone-password-open')), findsNothing,
        reason: 'phone entry only behind the V2 flag + loginEnabled');
    expect(find.byKey(const ValueKey('legal-privacy')), findsNothing,
        reason: 'no URL configured => no link');
  });

  testWidgets(
      'Option A (V1): social auth off => no Google/Apple, no Clerk, no hint',
      (tester) async {
    AppEnvironment.socialAuthTestOverride = false;
    AppEnvironment.googleConfiguredTestOverride = null;
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      StarKidsBootstrapApp(initialize: () async {}),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sign-in-google')), findsNothing);
    expect(find.byKey(const ValueKey('sign-in-apple')), findsNothing);
    expect(find.text('Продолжить с Google'), findsNothing);
    expect(
      find.text('Социальный вход пока не настроен для этого окружения.'),
      findsNothing,
    );
    // Clerk is never mounted, so it cannot contact its server at start.
    expect(find.byType(ClerkAuth), findsNothing);
    expect(AppEnvironment.hasClerkPublishableKey, isFalse);
  });

  test('Option A: production config needs no Clerk key or Google client', () {
    AppEnvironment.socialAuthTestOverride = false;
    AppEnvironment.googleConfiguredTestOverride = null;
    expect(AppEnvironment.hasClerkPublishableKey, isFalse);
    expect(AppEnvironment.hasGoogleSignInConfig, isFalse);
  });

  testWidgets(
      'Option A (V1): unauthenticated app opens the gate without any social entry',
      (tester) async {
    AppEnvironment.socialAuthTestOverride = false;
    AppEnvironment.googleConfiguredTestOverride = null;
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const StarKidsApp());
    await tester.pumpAndSettle();

    expect(find.byType(BBLogo), findsOneWidget);
    expect(find.text('Продолжить с Google'), findsNothing);
    expect(find.byKey(const ValueKey('sign-in-google')), findsNothing);
    expect(find.byKey(const ValueKey('sign-in-apple')), findsNothing);
    expect(find.text('Номер телефона'), findsNothing);
    expect(find.text('Код подтверждения'), findsNothing);
    expect(
      find.text('Социальный вход пока не настроен для этого окружения.'),
      findsNothing,
    );
    expect(find.byType(ClerkAuth), findsNothing);
  });

  testWidgets('unauthenticated app opens social auth gate', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const StarKidsApp());
    await tester.pumpAndSettle();

    expect(find.byType(BBLogo), findsOneWidget);
    expect(find.text('Продолжить с Google'), findsOneWidget);
    expect(find.text('Номер телефона'), findsNothing);
    expect(find.text('Код подтверждения'), findsNothing);
    expect(
      find.text('Социальный вход пока не настроен для этого окружения.'),
      findsOneWidget,
    );
  });

  testWidgets(
      'bootstrap shell renders social gate while initialization is pending', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final initialization = Completer<void>();
    await tester.pumpWidget(
      StarKidsBootstrapApp(initialize: () => initialization.future),
    );
    await tester.pump();

    expect(find.byType(BBLogo), findsOneWidget);
    expect(find.text('Продолжить с Google'), findsOneWidget);

    initialization.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('iOS sign-in offers the Apple-styled Sign in with Apple button',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    await tester.pumpWidget(const StarKidsApp());
    await tester.pumpAndSettle();

    expect(find.byType(SignInWithAppleButton), findsOneWidget);
    expect(find.text('Продолжить с Apple'), findsOneWidget);
    expect(find.text('Продолжить с Google'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
