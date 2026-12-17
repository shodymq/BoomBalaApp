import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/figma_branch_details.dart';

import 'local_branch_preview.dart';

void main() {
  setUpAll(() async {
    final rubik = FontLoader('AuthRubik')
      ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf'));
    final nunito = FontLoader('AuthNunitoVariable')
      ..addFont(rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf'));
    await rubik.load();
    await nunito.load();
  });

  testWidgets('branch actions and render at 390 by 844', (tester) async {
    final previousShadowSetting = debugDisableShadows;
    debugDisableShadows = false;
    try {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final actions = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(
          key: const ValueKey('branch-capture'),
          child: FigmaBranchDetails(
            branch: previewBranch,
            loading: false,
            mapTitle: 'Маршрут в 2ГИС',
            onBack: () => actions.add('back'),
            onMap: () => actions.add('map'),
            onCall: () => actions.add('call'),
            onWhatsApp: () => actions.add('whatsapp'),
            onPrices: () => actions.add('prices'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final context = tester.element(find.byType(FigmaBranchDetails));
        for (final asset in [
          'assets/images/figma_branch_entrance.png',
          'assets/images/figma_branch_pin.png',
          'assets/images/figma_branch_map.png',
        ]) {
          await precacheImage(AssetImage(asset), context);
        }
      });
      await tester.pumpAndSettle();

      await _capture(tester, 'flutter');

      await tester.tap(find.text('Построить маршрут'));
      await tester.tap(find.text('Позвонить'));
      await tester.tap(find.text('WhatsApp'));
      await tester.tap(find.text('Посмотреть цены'));
      await tester.tap(find.bySemanticsLabel('Назад'));
      expect(actions, ['map', 'call', 'whatsapp', 'prices', 'back']);
      expect(tester.takeException(), isNull);
    } finally {
      debugDisableShadows = previousShadowSetting;
    }
  });

  testWidgets('narrow viewport and larger text keep the map action usable',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAllTestValues();
    });
    var openedMap = false;
    await tester.pumpWidget(MaterialApp(
      home: FigmaBranchDetails(
        branch: previewBranch,
        loading: false,
        onBack: _noAction,
        onMap: () => openedMap = true,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Построить маршрут'));
    await tester.tap(find.text('Построить маршрут'));
    expect(openedMap, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading, empty and unavailable actions', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Future<void> showState(bool loading) => tester.pumpWidget(MaterialApp(
          home: RepaintBoundary(
            key: const ValueKey('branch-capture'),
            child: FigmaBranchDetails(
              branch: null,
              loading: loading,
              onBack: () {},
            ),
          ),
        ));

    await showState(true);
    await tester.runAsync(() async {
      final context = tester.element(find.byType(FigmaBranchDetails));
      await precacheImage(
        const AssetImage('assets/images/figma_branch_entrance.png'),
        context,
      );
    });
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _capture(tester, 'loading');
    await showState(false);
    await tester.pump();
    await _capture(tester, 'empty');
    expect(find.text('Филиал пока недоступен'), findsOneWidget);
    expect(find.text('Посмотреть цены'), findsNothing);

    await tester.pumpWidget(const MaterialApp(
      home: FigmaBranchDetails(
        branch: previewBranch,
        loading: false,
        onBack: _noAction,
      ),
    ));
    for (final label in ['Позвонить', 'WhatsApp', 'Построить маршрут']) {
      final button = tester.widget<InkWell>(
        find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
      );
      expect(button.onTap, isNull);
    }
    expect(tester.takeException(), isNull);
  });
}

void _noAction() {}

Future<void> _capture(WidgetTester tester, String name) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('branch-capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory(const String.fromEnvironment(
      'EVIDENCE_DIR',
      defaultValue: '/tmp/boombala-branch-evidence',
    ));
    await directory.create(recursive: true);
    await File('${directory.path}/$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}
