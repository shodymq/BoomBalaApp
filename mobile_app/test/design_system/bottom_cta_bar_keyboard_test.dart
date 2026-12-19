import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/design_system/widgets/star_kids_bottom_cta_bar.dart';

import '../helpers/test_app_harness.dart';

Widget _app() => buildTestApp(
      child: Scaffold(
        appBar: AppBar(title: const Text('t')),
        bottomNavigationBar: const StarKidsBottomCtaBar(
          child: SizedBox(key: Key('cta'), height: 56, width: double.infinity),
        ),
        body: ListView(children: [
          for (var i = 0; i < 12; i++) TextField(key: Key('f$i')),
        ]),
      ),
    );

Future<void> _setup(WidgetTester t, Size size, double textScale) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  t.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  final cases = <(Size, double)>[
    (const Size(390, 844), 1.0),
    (const Size(390, 844), 1.6),
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
  ];
  for (final (size, scale) in cases) {
    testWidgets('CTA stays above keyboard ${size.width}x${size.height} @$scale',
        (tester) async {
      await _setup(tester, size, scale);
      await tester.pumpWidget(_app());
      await tester.pump();

      // Closed keyboard: bar sits at the bottom with safe-area padding kept.
      final closed = tester.getRect(find.byKey(const Key('cta')));
      expect(closed.bottom, lessThanOrEqualTo(size.height - 34));
      expect(tester.takeException(), isNull);

      // Open keyboard (inset 300).
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      final open = tester.getRect(find.byKey(const Key('cta')));
      expect(open.bottom, lessThanOrEqualTo(size.height - 300));
      expect(open.height, closed.height);
      expect(tester.takeException(), isNull);

      // Body is shrunk once, not twice: its bottom meets the bar's top.
      final bar = tester.getRect(find.byType(StarKidsBottomCtaBar));
      final body = tester.getRect(find.byType(ListView));
      expect(body.bottom, lessThanOrEqualTo(bar.top + 0.5));
      expect(bar.top - body.bottom, lessThan(1));

      // Closed again: returns to the original position.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      expect(tester.getRect(find.byKey(const Key('cta'))), closed);
      expect(tester.takeException(), isNull);
    });
  }
}
