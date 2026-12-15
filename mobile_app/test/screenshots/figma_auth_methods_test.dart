import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/figma_auth_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/social_auth_gate_page.dart';

void main() {
  setUpAll(() async {
    final rubik = FontLoader('AuthRubik')
      ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf'));
    await rubik.load();
    final nunito = FontLoader('AuthNunito')
      ..addFont(rootBundle.load('assets/figma_auth/fonts/Nunito-SemiBold.ttf'));
    await nunito.load();
    final variable = FontLoader('AuthNunitoVariable')
      ..addFont(rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf'));
    await variable.load();
  });

  testWidgets('Figma review render and actions', (tester) async {
    debugDisableShadows = false;
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final key = GlobalKey();
      final actions = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: MediaQuery(
            data: const MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 44, bottom: 34)),
            child: Stack(children: [
              FigmaAuthMethods(
                phone: () => actions.add('phone'),
                google: () => actions.add('google'),
                apple: () => actions.add('apple'),
                guest: () => actions.add('guest'),
              ),
              const Positioned(
                  top: 15,
                  left: 26,
                  child: Text('9:41',
                      style: TextStyle(
                          color: Colors.white,
                          fontFamily: 'AuthNunito',
                          decoration: TextDecoration.none,
                          fontSize: 15,
                          fontWeight: FontWeight.bold))),
              Positioned(
                  bottom: 14,
                  left: 128,
                  child: Container(
                    width: 134,
                    height: 5,
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(3)),
                  )),
            ]),
          ),
        ),
      ));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
        final image = await boundary.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
            defaultValue: '/tmp/boombala-evidence'));
        await dir.create(recursive: true);
        await File('${dir.path}/flutter-review.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
      for (final label in [
        'Войти по телефону',
        'Продолжить с Google',
        'Продолжить с Apple',
        'Продолжить без входа'
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      expect(actions, ['phone', 'google', 'apple', 'guest']);
    } finally {
      debugDisableShadows = true;
    }
  });

  testWidgets('Capture default configuration of the real auth gate',
      (tester) async {
    debugDisableShadows = false;
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: const MediaQuery(
            data: MediaQueryData(
                size: Size(390, 844),
                padding: EdgeInsets.only(top: 44, bottom: 34)),
            child: SocialAuthGatePage(),
          ),
        ),
      ));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
        final image = await boundary.toImage(pixelRatio: 1);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
            defaultValue: '/tmp/boombala-evidence'));
        await dir.create(recursive: true);
        await File('${dir.path}/flutter-rc-default.png')
            .writeAsBytes(data!.buffer.asUint8List());
        image.dispose();
      });
    } finally {
      debugDisableShadows = true;
    }
  });

  testWidgets('Option A phone opens the existing password flow',
      (tester) async {
    debugDisableShadows = false;
    try {
      await http.runWithClient(() async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final key = GlobalKey();
        await tester.pumpWidget(MaterialApp(
          builder: (context, child) => SKTheme(
            colors: SKColorScheme.light(),
            dark: false,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 44, bottom: 34)),
              child: child!,
            ),
          ),
          home: RepaintBoundary(key: key, child: const SocialAuthGatePage()),
        ));
        await tester.pumpAndSettle();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 600)));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final boundary =
              tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
          final image = await boundary.toImage(pixelRatio: 1);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
              defaultValue: '/tmp/boombala-evidence'));
          await dir.create(recursive: true);
          await File('${dir.path}/flutter-option-a-fixture.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
        await tester.tap(find.text('Войти по телефону'));
        await tester.pumpAndSettle();
        expect(find.byType(PhonePasswordFlowPage), findsOneWidget);
      },
          () => MockClient((request) async {
                if (!request.url.path.endsWith('/auth/phone/config')) {
                  throw StateError('Unexpected request');
                }
                return http.Response(
                  File('test/fixtures/auth_v2/config_all_on.json')
                      .readAsStringSync(),
                  200,
                  headers: {'content-type': 'application/json'},
                );
              }));
    } finally {
      debugDisableShadows = true;
    }
  }, skip: !const bool.fromEnvironment('MOBILE_PHONE_PASSWORD_V2_ENABLED'));

  testWidgets('Narrow Kazakh layout supports large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
            size: Size(320, 640), textScaler: TextScaler.linear(1.5)),
        child: FigmaAuthMethods(
            kazakh: true,
            phone: () {},
            google: () {},
            apple: () {},
            guest: () {}),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Кірмей жалғастыру'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Unavailable actions are hidden and busy actions do not fire',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(
        MaterialApp(home: FigmaAuthMethods(phone: () => calls++, busy: true)));
    expect(find.text('Продолжить без входа'), findsNothing);
    expect(find.text('Продолжить с Google'), findsNothing);
    await tester.tap(find.text('Войти по телефону'));
    expect(calls, 0);
  });
}
