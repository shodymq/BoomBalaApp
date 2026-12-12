import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/design_system/widgets/sk_splash_view.dart';
import 'package:star_kids_mobile/core/design_system/widgets/sk_stepper.dart';
import 'package:star_kids_mobile/features/profile/presentation/widgets/profile_shimmer.dart';

// Reduce Motion is MediaQuery.disableAnimations. With it on, the decorative
// loops (splash dots, profile shimmer) must stop, so pumpAndSettle finishes.
// Before the fix both loops repeat forever and pumpAndSettle times out.
Widget _host({required bool reduce, required Widget child}) => MaterialApp(
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: SKTheme(dark: false, colors: SKColorScheme.light(), child: c!),
      ),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  slowHintTests();
  testWidgets('splash dots hold still under Reduce Motion', (tester) async {
    await tester.pumpWidget(_host(reduce: true, child: const SkSplashView()));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('splash dots still loop without Reduce Motion', (tester) async {
    await tester.pumpWidget(_host(reduce: false, child: const SkSplashView()));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('profile shimmer holds still under Reduce Motion',
      (tester) async {
    await tester.pumpWidget(_host(
      reduce: true,
      child: const ProfileShimmerBlock(height: 20, width: 140),
    ));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('stepper buttons have spoken labels', (tester) async {
    await tester.pumpWidget(_host(
      reduce: false,
      child: SkStepper(value: 1, onChanged: (_) {}),
    ));
    expect(find.byTooltip('Уменьшить'), findsOneWidget);
    expect(find.byTooltip('Увеличить'), findsOneWidget);
  });
}

void slowHintTests() {
  testWidgets('slow hint appears only after the delay and never blocks',
      (tester) async {
    await tester.pumpWidget(_host(
      reduce: false,
      child: const SkSplashView(slowHint: 'Проверяем защищённое хранилище…'),
    ));
    await tester.pump(const Duration(seconds: 7));
    expect(find.byKey(const ValueKey('splash-slow-hint')), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const ValueKey('splash-slow-hint')), findsOneWidget);
    expect(find.text('Проверяем защищённое хранилище…'), findsOneWidget);
  });

  testWidgets('no hint when none is configured', (tester) async {
    await tester.pumpWidget(_host(reduce: false, child: const SkSplashView()));
    await tester.pump(const Duration(seconds: 30));
    expect(find.byKey(const ValueKey('splash-slow-hint')), findsNothing);
  });
}
