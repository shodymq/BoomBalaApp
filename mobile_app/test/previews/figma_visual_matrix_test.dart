import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/figma_promotions.dart';

import 'local_auth_fixture.dart';
import 'local_full_demo.dart';

void main() {
  setUpAll(() async {
    final sdk = Platform.environment['FLUTTER_ROOT'];
    if (sdk != null) {
      final icons = File(
          '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(
                ByteData.view((await icons.readAsBytes()).buffer))))
          .load();
    }
    await (FontLoader('AuthNunito')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-SemiBold.ttf')))
        .load();
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
  });

  for (final locale in ['ru', 'kk']) {
    for (final theme in [ThemeMode.light, ThemeMode.dark]) {
      for (final size in [const Size(390, 844), const Size(320, 640)]) {
        final variant = '$locale-${theme.name}-${size.width.toInt()}';
        testWidgets('local visual routes $variant', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
          tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
          final shadows = debugDisableShadows;
          debugDisableShadows = false;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.view.resetPadding();
            tester.view.resetViewPadding();
          });

          try {
            await tester.pumpWidget(RepaintBoundary(
              key: const ValueKey('matrix-capture'),
              child: LocalFullDemo(
                  locale: locale, themeMode: theme, firstRun: false),
            ));
            await tester.pumpAndSettle();
            final initialNavigator =
                tester.state<NavigatorState>(find.byType(Navigator).first);
            initialNavigator.pushNamed('/local/auth');
            await tester.pumpAndSettle();
            await _capture(tester, 'auth-$variant');
            final phoneLabel =
                locale == 'kk' ? 'Телефон арқылы кіру' : 'Войти по телефону';
            await tester.ensureVisible(find.text(phoneLabel));
            await tester.tap(find.text(phoneLabel));
            await tester.pumpAndSettle();
            await _capture(tester, 'phone-$variant');
            await tester.enterText(find.byKey(const ValueKey('v2-phone')),
                KzPhoneMaskFormatter.format(previewPhone.substring(2)));
            await tester.pump();
            await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
            await tester.pumpAndSettle();
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 600)));
            await tester.pumpAndSettle();
            await tester.enterText(
                find.byKey(const ValueKey('v2-signin-phone')), '');
            FocusManager.instance.primaryFocus?.unfocus();
            await tester.pump();
            await _capture(tester, 'password-$variant');
            await tester.enterText(
                find.byKey(const ValueKey('v2-signin-phone')),
                KzPhoneMaskFormatter.format(previewPhone.substring(2)));
            await tester.pump();
            await tester.enterText(
                find.byKey(const ValueKey('v2-password')), previewPassword);
            await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
            await tester.pumpAndSettle();

            final navigator =
                tester.state<NavigatorState>(find.byType(Navigator).first);
            Future<void> open(String route) async {
              navigator.pushNamed(route);
              await tester.pumpAndSettle();
            }

            for (final entry in [
              ('branches', AppRoutes.branchSelection),
              ('branch', AppRoutes.branchDetails),
              ('prices', '/local/prices'),
              ('promotions', AppRoutes.promotions),
              ('birthdays', AppRoutes.birthdays),
              ('packages', '/local/packages'),
              ('request', AppRoutes.requests),
              ('profile', AppRoutes.profile),
            ]) {
              await open(entry.$2);
              expect(tester.takeException(), isNull, reason: entry.$1);
              if (entry.$1 == 'branches') {
                expect(
                    find.text(
                        locale == 'kk' ? 'Парк таңдаңыз' : 'Выберите парк'),
                    findsOneWidget);
              }
              if (entry.$1 == 'request') {
                expect(
                    find.text(
                        locale == 'kk' ? 'Күн және қонақтар' : 'Дата и гости'),
                    findsOneWidget);
              }
              if (entry.$1 == 'packages') {
                await tester.tap(find.text('STAR PARTY'));
                await tester.pumpAndSettle();
              }
              await _capture(tester, '${entry.$1}-$variant');
              if (entry.$1 == 'promotions') {
                await tester.tap(find.byType(FigmaPromoCard).first);
                await tester.pumpAndSettle();
                await _capture(tester, 'promotion-$variant');
                navigator.pop();
                await tester.pumpAndSettle();
              }
              navigator.pop();
              await tester.pumpAndSettle();
            }

            await open(AppRoutes.profile);
            final editProfile =
                find.text(locale == 'kk' ? 'Өңдеу' : 'Редактировать');
            await tester.tap(editProfile);
            await tester.pumpAndSettle();
            await _capture(tester, 'profileedit-$variant');
            navigator.pop();
            await tester.pumpAndSettle();
            final family =
                find.text(locale == 'kk' ? 'Менің отбасым' : 'Моя семья');
            await tester.ensureVisible(family);
            await tester.tap(family);
            await tester.pumpAndSettle();
            await _capture(tester, 'family-$variant');
            final addChild =
                find.text(locale == 'kk' ? 'Бала қосу' : 'Добавить ребёнка');
            await tester.tap(addChild);
            await tester.pumpAndSettle();
            await _capture(tester, 'childadd-$variant');
            navigator.pop();
            await tester.pumpAndSettle();
            navigator.pop();
            await tester.pumpAndSettle();
            final settings =
                find.text(locale == 'kk' ? 'Параметрлер' : 'Настройки');
            await tester.ensureVisible(settings);
            await tester.tap(settings);
            await tester.pumpAndSettle();
            await _capture(tester, 'settings-$variant');
            expect(tester.takeException(), isNull);
          } finally {
            debugDisableShadows = shadows;
          }
        });
      }
    }
  }
}

Future<void> _capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('EVIDENCE_DIR');
  if (directory.isEmpty) return;
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('matrix-capture')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File('$directory/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
