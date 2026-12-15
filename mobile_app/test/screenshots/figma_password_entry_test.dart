import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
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

  testWidgets('Password entry renders and uses the existing password flow',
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
                initialStep: PhoneV2Step.signIn,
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
              defaultValue: '/tmp/boombala-password-evidence'));
          await dir.create(recursive: true);
          await File('${dir.path}/$name.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('flutter-empty');
      final phone = find.byKey(const ValueKey('v2-signin-phone'));
      final password = find.byKey(const ValueKey('v2-password'));
      final submit = find.byKey(const ValueKey('v2-signin-submit'));
      await tester.tap(password);
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('Пароль должен содержать'), findsNothing);
      expect(find.text('Введите корректный номер телефона'), findsOneWidget);
      expect(repo.calls, 0);
      await tester.enterText(phone, '77011234567');
      await tester.tap(password);
      await tester.pumpAndSettle();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('Пароль должен содержать'), findsOneWidget);
      await tester.showKeyboard(password);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.takeException(), isNull);
      await capture('flutter-validation');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('v2-toggle-password')));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextField>(find.descendant(
                  of: password, matching: find.byType(TextField)))
              .obscureText,
          isFalse);
      await tester.enterText(password, 'correct horse battery');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(submit.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(submit).dy, lessThanOrEqualTo(544));
      repo.failWith = const PhonePasswordException('invalid_credentials');
      await tester.tap(submit);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<TextField>(find.descendant(
                  of: password, matching: find.byType(TextField)))
              .focusNode!
              .hasFocus,
          isFalse);
      expect(repo.calls, 1);
      expect(find.text('Неверный номер или пароль.'), findsOneWidget);
      expect(find.byKey(const ValueKey('v2-signin-use-key')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('v2-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('v2-gateway-phone')), findsOneWidget);
    } finally {
      debugDisableShadows = true;
    }
  });
}
