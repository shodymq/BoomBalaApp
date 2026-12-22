import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/figma_branch_selection.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';

import 'local_discovery_fixture.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/figma_promotions.dart';
import 'package:star_kids_mobile/features/tickets/presentation/sheets/figma_ticket_prices.dart';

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
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
  });

  void viewport(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets('branch selection, map, back, and empty states', (tester) async {
    viewport(tester, const Size(390, 844));
    final actions = <String>[];
    await _show(
        tester,
        FigmaBranchSelection(
          branches: const [branch],
          selectedId: branch.id,
          onBack: () => actions.add('back'),
          onSelect: (value) => actions.add(value.id),
          onMap: (value) => actions.add('map:${value.id}'),
        ));
    await _capture(tester, 'branches');
    await tester.tap(find.text('Построить маршрут'));
    await tester.tap(find.text('Выбрать парк'));
    await tester.tap(find.bySemanticsLabel('Назад'));
    expect(actions, ['map:test-almaty', 'test-almaty', 'back']);
    await _show(
        tester,
        FigmaBranchSelection(
          branches: const [],
          selectedId: '',
          loading: true,
          onBack: () {},
          onSelect: (_) {},
          onMap: (_) {},
        ));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await _show(
        tester,
        FigmaBranchSelection(
          branches: const [],
          selectedId: '',
          onBack: () {},
          onSelect: (_) {},
          onMap: (_) {},
        ));
    expect(find.text('Филиалы пока недоступны'), findsOneWidget);
    expect(find.text('Выбрать парк'), findsNothing);
  });

  testWidgets('prices filter only published day labels and open conditions',
      (tester) async {
    viewport(tester, const Size(390, 844));
    var conditions = false;
    await _show(
        tester,
        FigmaTicketPrices(
            config: prices,
            onBack: () {},
            onConditions: () => conditions = true));
    await _capture(tester, 'prices');
    expect(find.text('Бесплатно'), findsOneWidget);
    expect(find.text('1–2 года'), findsOneWidget);
    expect(find.text('4 000 ₸'), findsOneWidget);
    await tester.tap(find.text('Выходные'));
    await tester.pump();
    expect(find.text('1–2 года'), findsNothing);
    expect(find.text('5 000 ₸'), findsOneWidget);
    await tester.tap(find.text('Открыть условия'));
    expect(conditions, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('promotion cards open the selected offer', (tester) async {
    viewport(tester, const Size(390, 844));
    String? opened;
    await _show(
        tester,
        FigmaScreen(
          title: 'Акции',
          footer: FigmaTabBar(current: 'home', onChanged: (_) {}),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            for (final entry in offers.asMap().entries) ...[
              FigmaPromoCard(
                  offer: entry.value,
                  index: entry.key,
                  onTap: () => opened = entry.value.id),
              const SizedBox(height: 12),
            ],
          ]),
        ));
    await _capture(tester, 'promotions');
    await tester.tap(find.text('Именинникам'));
    expect(opened, 'birthday');
    expect(tester.takeException(), isNull);
  });

  testWidgets('promotion detail shows published action', (tester) async {
    viewport(tester, const Size(390, 844));
    var action = false;
    const offer = PromotionOffer(
      id: 'weekday',
      title: 'Праздники в будни',
      description: 'На все пакеты по будням',
      badgeLabel: '−30%',
      imagePath: '',
      branchIds: [],
      ctaLabel: 'Выбрать пакет',
    );
    await _show(
        tester,
        FigmaPromotionDetail(
            offer: offer, onBack: () {}, onAction: () => action = true));
    await _capture(tester, 'promotion-detail');
    await tester.tap(find.text('Выбрать пакет'));
    expect(action, isTrue);
  });

  testWidgets('narrow layouts and enlarged text remain usable', (tester) async {
    viewport(tester, const Size(320, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await _show(
        tester,
        FigmaBranchSelection(
          branches: const [branch],
          selectedId: branch.id,
          onBack: () {},
          onSelect: (_) {},
          onMap: (_) {},
        ));
    await tester.scrollUntilVisible(find.text('Построить маршрут'), 200,
        scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
    await _show(tester,
        FigmaTicketPrices(config: prices, onBack: () {}, onConditions: null));
    expect(tester.takeException(), isNull);
    expect(find.text('Открыть условия'), findsNothing);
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
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _capture(WidgetTester tester, String name) async {
  final previousShadows = debugDisableShadows;
  debugDisableShadows = false;
  try {
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final directory = Directory(const String.fromEnvironment('EVIDENCE_DIR',
          defaultValue: '/tmp/boombala-discovery'));
      await directory.create(recursive: true);
      await File('${directory.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  } finally {
    debugDisableShadows = previousShadows;
  }
}
