import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/figma_birthday.dart';

import 'local_birthday_fixture.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
  });

  testWidgets('overview opens packages and the selected detail',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var opened = '';
    await _show(
        tester,
        FigmaBirthdayOverview(
          packages: previewPackages,
          footer: FigmaTabBar(current: 'gift', onChanged: (_) {}),
          onPackages: () => opened = 'packages',
          onPackage: (package) => opened = package.id,
        ));
    await _capture(tester, 'overview');
    await tester.tap(find.text('STAR'));
    expect(opened, 'preview-star');
    await tester.tap(find.text('Сравнить пакеты'));
    expect(opened, 'packages');

    await _show(
        tester,
        FigmaBirthdayPackages(
          packages: previewPackages,
          initialId: 'preview-star',
          onBack: () => opened = 'back',
          onDetails: (package) => opened = 'detail:${package.id}',
          onContinue: (package) => opened = 'request:${package.id}',
        ));
    await _capture(tester, 'packages');
    await tester.tap(find.text('HAPPY PARTY'));
    await tester.pump();
    await tester.tap(find.text('Продолжить с HAPPY'));
    expect(opened, 'request:preview-happy');
    await tester.tap(find.text('Что входит').first);
    expect(opened, 'detail:preview-happy');
    await tester.tap(find.bySemanticsLabel('Назад'));
    expect(opened, 'back');
    expect(tester.takeException(), isNull);
  });

  testWidgets('detail uses published information and respects action gate',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1250);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var requested = false;
    await _show(
        tester,
        FigmaBirthdayDetail(
          package: previewPackages.first,
          onBack: () {},
          onContinue: () => requested = true,
        ));
    await _capture(tester, 'happy-detail');
    expect(find.text('Комната 4 ч'), findsOneWidget);
    await tester.ensureVisible(find.text('Узнать о свободной дате'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Узнать о свободной дате'));
    expect(requested, isTrue);
    await _show(
        tester,
        FigmaBirthdayDetail(
          package: previewPackages[1],
          onBack: () {},
        ));
    expect(find.text('Узнать о свободной дате'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('STAR shows three labeled stats and opens its request',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    String? requestedId;
    final star = previewPackages.singleWhere((p) => p.id == 'preview-star');
    await _show(
        tester,
        FigmaBirthdayDetail(
          package: star,
          onBack: () {},
          onContinue: () => requestedId = star.id,
        ));
    for (final label in [
      '7',
      'детей',
      '1,5 ч',
      'программа',
      '2',
      'аниматора'
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    for (final label in [
      '55 930 ₸',
      'будни −30%',
      '79 900 ₸',
      'выходные',
      '−23 970 ₸'
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.ensureVisible(find.text('Узнать о свободной дате'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Узнать о свободной дате'));
    expect(requestedId, 'preview-star');
    expect(tester.takeException(), isNull);
  });

  testWidgets('capture other published package details', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    for (final entry in [
      (previewPackages[1], 1250.0, 'star-detail'),
      (previewPackages[2], 1370.0, 'boom-detail')
    ]) {
      tester.view.physicalSize = Size(390, entry.$2);
      await _show(
          tester,
          FigmaBirthdayDetail(
            package: entry.$1,
            onBack: () {},
            onContinue: () {},
          ));
      expect(find.text('ОПТИМАЛЬНЫЙ ВЫБОР'),
          entry.$1.isFeatured ? findsOneWidget : findsNothing);
      await _capture(tester, entry.$3);
    }
  });
}

Future<void> _show(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(
      home: RepaintBoundary(
    key: const ValueKey('capture'),
    child: child,
  )));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  final previous = debugDisableShadows;
  debugDisableShadows = false;
  try {
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
          defaultValue: '/tmp/boombala-birthday'));
      await dir.create(recursive: true);
      await File('${dir.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  } finally {
    debugDisableShadows = previous;
  }
}
