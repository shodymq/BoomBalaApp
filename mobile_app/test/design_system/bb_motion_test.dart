import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/design_system/motion/bb_motion.dart';
import 'package:star_kids_mobile/core/design_system/widgets/star_kids_motion.dart';

Widget _host(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(
            body:
                Center(child: SizedBox(width: 400, height: 200, child: child))),
      ),
    );

void main() {
  test('stagger is capped so late items never wait', () {
    expect(BBMotion.stagger(0), Duration.zero);
    expect(
        BBMotion.stagger(100), BBMotion.staggerStep * BBMotion.staggerMaxItems);
    expect(starKidsStaggerDelay(100), const Duration(milliseconds: 240));
  });

  testWidgets('reveal shows content without travel under Reduce Motion',
      (tester) async {
    await tester.pumpWidget(
        _host(const StarKidsReveal(child: Text('x')), reduce: true));
    await tester.pump();
    await tester.pump(BBMotion.reducedFade);
    final slide = tester.widget<AnimatedSlide>(find.byType(AnimatedSlide));
    expect(slide.offset, Offset.zero);
    expect(slide.duration, Duration.zero);
  });

}
