import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_gen.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/figma_gen/screens/index.dart';

Widget _app(Widget home) => MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('kk')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    );

void main() {
  setUpAll(() async {
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
    // Icons font is not needed on these pages.
    expect(Platform.environment, isNotNull);
  });

  setUp(() => gGenAnimations = true);
  tearDown(() => gGenAnimations = false);

  testWidgets('onboarding photo mosaic drifts: outer columns up, middle down',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(figmaGenScreens['onb1']!(const {}, const {})));
    await tester.pump();
    double top(int i) => tester.getTopLeft(find.byType(DecoratedBox).at(i)).dy;
    final tiles = find.descendant(
        of: find.byType(ClipRect), matching: find.byType(DecoratedBox));
    final before = [
      for (var i = 0; i < 6; i++) tester.getTopLeft(tiles.at(i)).dy
    ];
    await tester.pump(const Duration(milliseconds: 2600));
    final after = [
      for (var i = 0; i < 6; i++) tester.getTopLeft(tiles.at(i)).dy
    ];
    expect(top(0), isA<double>());
    expect(after[0], closeTo(before[0] - 36, 1)); // column 1
    expect(after[2], closeTo(before[2] + 36, 1)); // column 2
    expect(after[4], closeTo(before[4] - 36, 1)); // column 3
  });

  testWidgets('SMS code and phone slots take real input', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? code;
    await tester.pumpWidget(_app(figmaGenScreens['sms']!(const {}, {
      'Code': GenCodeField(onDone: (v) => code = v),
    })));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '482915');
    await tester.pump();
    expect(code, '482915');
    expect(find.text('4'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);

    await tester.pumpWidget(_app(figmaGenScreens['restore']!(const {}, {
      'Input / Номер телефона': const GenTextInput(
          hint: '+7  (___) ___-__-__',
          keyboardType: TextInputType.phone,
          formatters: [KzPhoneMaskFormatter()]),
    })));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '7015550101');
    await tester.pump();
    expect(find.text('+7 (701) 555-01-01'), findsOneWidget);
  });

  testWidgets('language and theme sheet marks the chosen option',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var lang = 'ru';
    var mode = ThemeMode.light;
    late StateSetter set;
    await tester.pumpWidget(_app(StatefulBuilder(builder: (context, s) {
      set = s;
      Widget l(String label, String code) => GenRadioChoice(
          label: label,
          selected: lang == code,
          onTap: () => set(() => lang = code));
      Widget t(String label, ThemeMode m) => GenThemeChip(
          label: label,
          width: 94,
          selected: mode == m,
          onTap: () => set(() => mode = m));
      return Scaffold(
          body: Column(children: [
        l('Русский', 'ru'),
        l('Қазақша', 'kk'),
        t('Светлая', ThemeMode.light),
        t('Тёмная', ThemeMode.dark),
      ]));
    })));
    bool selected(String label) {
      final radio = find.ancestor(
          of: find.text(label), matching: find.byType(GenRadioChoice));
      if (radio.evaluate().isNotEmpty) {
        return tester.widget<GenRadioChoice>(radio).selected;
      }
      return tester
          .widget<GenThemeChip>(find.ancestor(
              of: find.text(label), matching: find.byType(GenThemeChip)))
          .selected;
    }

    expect(selected('Русский'), isTrue);
    expect(selected('Қазақша'), isFalse);
    expect(selected('Светлая'), isTrue);
    await tester.tap(find.text('Қазақша'));
    await tester.tap(find.text('Тёмная'));
    await tester.pump();
    expect(selected('Русский'), isFalse);
    expect(selected('Қазақша'), isTrue);
    expect(selected('Светлая'), isFalse);
    expect(selected('Тёмная'), isTrue);
  });
}
