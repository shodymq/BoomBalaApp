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

  testWidgets('create password uses one field and required consent',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAllTestValues();
    });

    final repository = FakePhonePasswordRepository();
    final controller = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: repository,
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(buildTestApp(
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 44, bottom: 34),
          ),
          child: RepaintBoundary(
            key: boundaryKey,
            child: PhonePasswordFlowPage(
              controller: controller,
              consentVersion: 'local-preview',
              secretScreen: FakeSecretScreen(),
              initialStep: PhoneV2Step.create,
              initialPhone: '+77011234567',
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Повторите пароль'), findsNothing);
    expect(find.byKey(const ValueKey('v2-consent')), findsOneWidget);
    final submit = tester.widget<InkWell>(
      find.byKey(const ValueKey('v2-create-submit')),
    );
    expect(submit.onTap, isNull);
    expect(repository.calls, 0);

    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundaryKey),
      );
      final image = await boundary.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final directory = Directory('../evidence/figma-createpass');
      await directory.create(recursive: true);
      await File('${directory.path}/flutter-create-empty.png')
          .writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
    expect(tester.takeException(), isNull);
  });
}
