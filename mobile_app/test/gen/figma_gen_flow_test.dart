import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_gen.dart';
import 'package:star_kids_mobile/features/figma_gen/screens/index.dart';
import 'package:star_kids_mobile/features/figma_gen/screens/links.dart';

/// Clicks through the Figma prototype links of the generated pages.
void main() {
  setUpAll(() async {
    gGenAnimations = false;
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

  test('every prototype link points to a generated screen or an external one',
      () {
    for (final entry in figmaGenLinks.entries) {
      expect(figmaGenScreens.containsKey(entry.key), isTrue, reason: entry.key);
      for (final link in entry.value) {
        final target = link.$3;
        expect(
            target == 'BACK' ||
                target.startsWith('ext:') ||
                figmaGenScreens.containsKey(target),
            isTrue,
            reason: '${entry.key} -> $target');
      }
    }
  });

  testWidgets('prototype click-through works across generated screens',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final external = <String>[];
    late GlobalKey<NavigatorState> nav;
    nav = GlobalKey<NavigatorState>();
    Widget build(String slug) {
      void go(String target) {
        if (target == 'BACK') {
          nav.currentState!.pop();
        } else if (target.startsWith('ext:')) {
          external.add(target.substring(4));
        } else {
          nav.currentState!
              .push(MaterialPageRoute<void>(builder: (_) => build(target)));
        }
      }

      return figmaGenScreens[slug]!({
        for (final l in figmaGenLinks[slug] ?? const [])
          '${l.$1}#${l.$2}': () => go(l.$3),
      }, const {});
    }

    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('kk')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: build('onb1'),
    ));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: text);
    }

    // Onboarding -> language -> welcome -> methods (external).
    await tap('Далее');
    await tap('Далее');
    await tap('Начать');
    expect(find.text('Выберите язык'), findsOneWidget);
    await tap('Русский');
    await tap('Войти или зарегистрироваться');
    expect(external.last, '24:90');
    // Rooms: list -> room -> booking (external date screen).
    nav.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => build('rooms')));
    await tester.pumpAndSettle();
    await tap('Magic Room');
    expect(find.text('Что внутри'), findsOneWidget);
    await tap('Узнать о бронировании');
    expect(external.last, '79:2');
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    // Ticket purchase chain: detail -> purchased -> QR.
    nav.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => build('ticketdetail')));
    await tester.pumpAndSettle();
    await tap('Уточнить в парке');
    expect(find.text('Билет куплен!'), findsOneWidget);
    await tap('Открыть билет');
    expect(find.text('Пропуск в парк'), findsOneWidget);
    await tap('К билетам');
    expect(external.last, '24:461');
    // Requests: list -> detail -> back.
    nav.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => build('requests')));
    await tester.pumpAndSettle();
    await tap('STAR PARTY');
    expect(find.text('Отменить заявку'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
