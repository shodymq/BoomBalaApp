import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/design_system/motion/bb_celebration.dart';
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

  testWidgets('celebration burst is confined to the right zone',
      (tester) async {
    await tester.pumpWidget(_host(const BBCelebrationBurst(
      zoneFraction: 0.4,
      child: SizedBox.expand(),
    )));
    await tester.pump(const Duration(milliseconds: 50));
    final clip = find.descendant(
      of: find.byType(BBCelebrationBurst),
      matching: find.byType(ClipRect),
    );
    expect(clip, findsOneWidget);
    final rect = tester.getRect(clip);
    final host = tester.getRect(find.byType(BBCelebrationBurst));
    // Zone is the right 40% only: text column (left 60%) is never reached.
    expect(rect.left, greaterThanOrEqualTo(host.left + host.width * 0.6 - 0.5));
    expect(rect.right, lessThanOrEqualTo(host.right + 0.5));
    expect(find.byType(ConfettiWidget), findsOneWidget);
    expect(find.byType(IgnorePointer), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no confetti under Reduce Motion', (tester) async {
    await tester.pumpWidget(_host(
        const BBCelebrationBurst(child: SizedBox.expand()),
        reduce: true));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(ConfettiWidget), findsNothing);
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

  testWidgets('burst does not change how its child lays out', (tester) async {
    // Regression: a loose Stack shrank the child to its content width and
    // pulled the mascot into the text column.
    await tester.pumpWidget(_host(const BBCelebrationBurst(
      child: Stack(children: [
        Positioned(
            right: 0,
            top: 0,
            child: SizedBox(key: Key('m'), width: 10, height: 10)),
        Padding(padding: EdgeInsets.all(8), child: Text('x')),
      ]),
    )));
    await tester.pump();
    final host = tester.getRect(find.byType(BBCelebrationBurst));
    final m = tester.getRect(find.byKey(const Key('m')));
    expect(m.right, closeTo(host.right, 0.5));
    await tester.pumpWidget(const SizedBox());
  });
}
