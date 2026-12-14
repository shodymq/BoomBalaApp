import 'dart:async';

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
    AppEnvironment.googleConfiguredTestOverride = true;
    addTearDown(() => AppEnvironment.googleConfiguredTestOverride = null);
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
