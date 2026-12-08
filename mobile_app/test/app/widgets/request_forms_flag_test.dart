import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/widgets/star_kids_quick_actions_sheet.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/design_system/widgets/star_kids_birthday_package_card.dart';

Widget _host(Widget child) => MaterialApp(
      builder: (context, c) => SKTheme(
        dark: false,
        colors: SKColorScheme.light(),
        child: c!,
      ),
      home: Scaffold(body: child),
    );

Future<void> _openSheet(WidgetTester tester) async {
  await tester.pumpWidget(_host(Builder(
    builder: (context) => TextButton(
      onPressed: () => showStarKidsQuickActionsSheet(context),
      child: const Text('open'),
    ),
  )));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => AppEnvironment.requestFormsTestOverride = null);

  group('MOBILE_REQUEST_FORMS_ENABLED=false hides request CTAs', () {
    testWidgets('quick actions: no birthday request tile', (tester) async {
      AppEnvironment.requestFormsTestOverride = false;
      await _openSheet(tester);
      expect(find.text('Мой QR'), findsOneWidget);
      expect(find.text('Забронировать день рождения'), findsNothing);
    });

    testWidgets('quick actions: tile present when enabled', (tester) async {
      AppEnvironment.requestFormsTestOverride = true;
      await _openSheet(tester);
      expect(find.text('Забронировать день рождения'), findsOneWidget);
    });

    testWidgets('package card without an action shows no dead button',
        (tester) async {
      await tester.pumpWidget(_host(const SingleChildScrollView(
        child: StarKidsBirthdayPackageCard(
          title: 'Пакет',
          priceLabel: '1',
          guestLabel: '1',
          description: 'd',
          highlights: <String>[],
          imagePath: 'assets/images/birthday_hero.jpg',
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.text('Оставить заявку'), findsNothing);
    });
  });
}
