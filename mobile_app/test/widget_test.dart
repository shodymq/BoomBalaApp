import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:star_kids_mobile/core/design_system/widgets/bb_brand.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/bootstrap/star_kids_bootstrap_app.dart';
import 'package:star_kids_mobile/app/app.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ServiceRegistry.mobileAuthController.logout();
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
