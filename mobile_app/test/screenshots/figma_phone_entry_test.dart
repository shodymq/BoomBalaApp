import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';

import '../helpers/fake_phone_password.dart';
import '../helpers/test_app_harness.dart';

void main() {
  setUpAll(() async {
    for (final pair in [
      ('AuthRubik', 'Rubik.ttf'),
      ('AuthNunitoVariable', 'Nunito-Variable.ttf'),
    ]) {
      final loader = FontLoader(pair.$1)
        ..addFont(rootBundle.load('assets/figma_auth/fonts/${pair.$2}'));
      await loader.load();
    }
  });

  testWidgets('Phone entry renders, validates and follows the password flow',
      (tester) async {
    debugDisableShadows = false;
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });
      final repo = FakePhonePasswordRepository();
      final controller = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: repo,
        recoveryHandleStore: MemoryHandleStore(),
        phonePasswordAllowed: () => true,
      );
      final key = GlobalKey();
      await tester.pumpWidget(buildTestApp(
        child: RepaintBoundary(
          key: key,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 44, bottom: 34),
              ),
              child: PhonePasswordFlowPage(
                controller: controller,
                consentVersion: 'test',
                secretScreen: FakeSecretScreen(),
              ),
            ),
          ),
        ),
      ));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pumpAndSettle();

      Future<void> capture(String name) async {
        await tester.runAsync(() async {
          final boundary =
              tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
          final image = await boundary.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
              defaultValue: '/tmp/boombala-phone-evidence'));
          await dir.create(recursive: true);
          await File('${dir.path}/$name.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('flutter-empty');
      final next = find.byKey(const ValueKey('v2-phone-continue'));
      final field = find.byKey(const ValueKey('v2-phone'));
      expect(tester.widget<InkWell>(next).onTap, isNull);
      await tester.tap(find.byKey(const ValueKey('v2-phone-password')));
      await tester.pumpAndSettle();
      expect(find.text('Введите корректный номер телефона'), findsOneWidget);
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await tester.showKeyboard(field);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.takeException(), isNull);
      await capture('flutter-validation');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.enterText(field, '7011234');
      await tester.pump();
      expect(find.text('Введите корректный номер телефона'), findsNothing);
      expect(tester.widget<InkWell>(next).onTap, isNull);
      await tester.enterText(field, '77011234567');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(next.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(next).dy, lessThanOrEqualTo(544));
      await tester.tap(next);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-gateway-phone')), findsOneWidget);
      expect(repo.calls, 0);
      await tester.tap(find.byKey(const ValueKey('v2-change-phone')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('v2-phone-password')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-password')), findsOneWidget);
      expect(repo.calls, 0);
    } finally {
      debugDisableShadows = true;
    }
  });

  testWidgets('Back returns from phone entry to the previous route',
      (tester) async {
    final controller = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: FakePhonePasswordRepository(),
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
    await tester.pumpWidget(buildTestApp(
      child: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => PhonePasswordFlowPage(
                  controller: controller,
                  consentVersion: 'test',
                  secretScreen: FakeSecretScreen(),
                ),
              ),
            ),
            child: const Text('Открыть телефон'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Открыть телефон'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('v2-back')));
    await tester.pumpAndSettle();
    expect(find.text('Открыть телефон'), findsOneWidget);
  });
}
