import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_gen.dart';
import 'package:star_kids_mobile/features/figma_gen/screens/index.dart';

/// Renders generated pages at 390 x 844 and writes PNGs to EVIDENCE_DIR for
/// comparison with the Figma export. Does nothing without EVIDENCE_DIR.
void main() {
  setUpAll(() async {
    gGenAnimations = false;
    final sdk = Platform.environment['FLUTTER_ROOT'];
    if (sdk != null) {
      final icons = File(
          '$sdk/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await (FontLoader('MaterialIcons')
            ..addFont(Future.value(
                ByteData.view((await icons.readAsBytes()).buffer))))
          .load();
    }
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
  });

  final pages = {
    for (final e in figmaGenScreens.entries) e.key: e.value(const {}, const {}),
  };

  for (final locale in ['ru', 'kk']) {
    for (final dark in [false, true]) {
      testWidgets('generated pages render $locale ${dark ? 'dark' : 'light'}',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
        tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
        addTearDown(tester.view.reset);
        for (final entry in pages.entries) {
          await tester.pumpWidget(RepaintBoundary(
            key: const ValueKey('capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: Locale(locale),
              supportedLocales: const [Locale('ru'), Locale('kk')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: ThemeData(
                  brightness: dark ? Brightness.dark : Brightness.light),
              home: entry.value,
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: entry.key);
          const dir = String.fromEnvironment('EVIDENCE_DIR');
          if (dir.isEmpty) continue;
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 200)));
          await tester.pump();
          final boundary = tester.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')));
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(dir).create(recursive: true);
            await File(
                    '$dir/${entry.key}-$locale-${dark ? 'dark' : 'light'}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }
      });
    }
  }
}
