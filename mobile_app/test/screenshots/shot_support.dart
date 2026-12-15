import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Screenshot harness for widget-test renders.
final shotKey = GlobalKey();
const shotDir =
    String.fromEnvironment('SHOT_DIR', defaultValue: '/tmp/bb_shots');
const shotTag = String.fromEnvironment('SHOT_TAG', defaultValue: 'after');

/// Flutter SDK material fonts; resolved from FLUTTER_ROOT so CI works too.
final _sdkFonts = '${Platform.environment['FLUTTER_ROOT'] ?? ''}'
    '/bin/cache/artifacts/material_fonts';

Future<ByteData> _bytes(String path) async =>
    ByteData.view(Uint8List.fromList(await File(path).readAsBytes()).buffer);

Future<void> loadShotFonts() async {
  for (final (family, files) in const [
    ('Rubik', ['assets/fonts/Rubik-Variable.ttf']),
    ('Nunito', [
      'google_fonts/Nunito-Regular.ttf',
      'google_fonts/Nunito-ExtraBold.ttf',
      'google_fonts/Nunito-Black.ttf',
    ]),
    ('GeistMono', ['assets/fonts/GeistMono-Regular.ttf']),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load(file));
    }
    await loader.load();
  }
  // Icons/Roboto are only needed for readable screenshots; skip if absent.
  if (!File('$_sdkFonts/MaterialIcons-Regular.otf').existsSync()) return;
  final icons = FontLoader('MaterialIcons')
    ..addFont(_bytes('$_sdkFonts/MaterialIcons-Regular.otf'));
  await icons.load();
  Future<void> alias(String family, String file) async {
    final l = FontLoader(family)..addFont(_bytes('$_sdkFonts/$file'));
    await l.load();
  }

  await alias('Roboto', 'Roboto-Regular.ttf');
}

Future<void> shot(WidgetTester tester, String name) async {
  // Let asset images decode (they resolve outside the fake-async zone).
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
  await tester.runAsync(() async {
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
    final image = await boundary.toImage(pixelRatio: 3);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(shotDir).create(recursive: true);
    await File('$shotDir/${shotTag}_$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
  });
}
