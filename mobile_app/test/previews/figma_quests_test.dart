import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_gen.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/loyalty/presentation/pages/figma_bonuses.dart';
import 'package:star_kids_mobile/features/quests/presentation/pages/figma_quests.dart';

import 'local_auth_fixture.dart';
import 'local_full_demo.dart';

const _steps = [
  QuestStep(
      id: 'child',
      title: 'Добавьте ребёнка',
      titleKk: 'Баланы қосыңыз',
      art: 'assets/images/figma_child_bear.png',
      reward: 50,
      done: true),
  QuestStep(
      id: 'park',
      title: 'Выберите парк',
      titleKk: 'Парк таңдаңыз',
      art: 'assets/images/figma_branch_entrance.png',
      reward: 30),
  QuestStep(
      id: 'rooms',
      title: 'Комнаты',
      titleKk: 'Бөлмелер',
      art: 'assets/images/figma_room_roblox.png',
      reward: 30),
  QuestStep(
      id: 'ticket',
      title: 'Первый билет',
      titleKk: 'Алғашқы билет',
      art: 'assets/images/figma_home_ticket.png',
      reward: 100),
];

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

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home, {String locale = 'ru'}) => RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(locale),
          supportedLocales: const [Locale('ru'), Locale('kk')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: home,
        ),
      );

  Future<void> capture(WidgetTester tester, String name) async {
    const dir = String.fromEnvironment('EVIDENCE_DIR');
    if (dir.isEmpty) return;
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(dir).create(recursive: true);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets('first-steps screens render and call their actions',
      (tester) async {
    viewport(tester);
    QuestStep? opened;
    var back = 0;
    await tester.pumpWidget(app(FigmaQuestsPage(
        steps: _steps, onBack: () => back++, onStep: (s) => opened = s)));
    await tester.pumpAndSettle();
    await capture(tester, 'quests');
    expect(find.text('1 из 4'), findsOneWidget);
    await tester.tap(find.text('Перейти').at(1));
    expect(opened?.id, 'rooms');
    await tester.tap(find.bySemanticsLabel('Назад'));
    expect(back, 1);

    var skipped = false;
    String? savedName;
    String? savedAge;
    await tester.pumpWidget(app(FigmaChildIntroPage(
      initialName: 'Амина',
      initialAge: '3–5',
      onSkip: () => skipped = true,
      onContinue: (name, age) {
        savedName = name;
        savedAge = age;
      },
    )));
    await tester.pumpAndSettle();
    await capture(tester, 'intro');

    // With the keyboard open the Continue button must stay above it.
    final dpr = tester.view.devicePixelRatio;
    tester.view.viewInsets = FakeViewPadding(bottom: 336 * dpr);
    await tester.pumpAndSettle();
    final keyboardTop = tester.view.physicalSize.height / dpr - 336;
    expect(tester.getRect(find.text('Продолжить')).bottom,
        lessThanOrEqualTo(keyboardTop));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('6–9'));
    await tester.pump();
    await tester.tap(find.text('Продолжить'));
    expect([savedName, savedAge], ['Амина', '6–9']);
    await tester.tap(find.text('Пропустить'));
    expect(skipped, isTrue);

    var pressed = 0;
    await tester.pumpWidget(app(FigmaQuestResultPage(
      scene: 'assets/images/figma_quest_done_scene.png',
      title: 'Шаг выполнен!',
      subtitle: '+50 бонусов · шаг 2 из 4',
      dots: (done: 2, total: 4),
      buttonLabel: 'К следующему шагу',
      onPressed: () => pressed++,
    )));
    await tester.pumpAndSettle();
    await capture(tester, 'done');
    await tester.tap(find.text('К следующему шагу'));
    expect(pressed, 1);

    await tester.pumpWidget(app(FigmaQuestResultPage(
      scene: 'assets/images/figma_quest_complete_scene.png',
      title: 'Все шаги пройдены!',
      subtitle: 'Ваш подарок и бонусы уже ждут вас',
      buttonLabel: 'Забрать награду',
      onPressed: () => pressed++,
    )));
    await tester.pumpAndSettle();
    await capture(tester, 'complete');
    expect(tester.takeException(), isNull);

    var home = 0;
    await tester
        .pumpWidget(app(FigmaBonusesPage(onBack: () {}, onHome: () => home++)));
    await tester.pumpAndSettle();
    await capture(tester, 'bonuses');
    expect(find.text('Баланс пока недоступен'), findsOneWidget);
    await tester.tap(find.text('На главную'));
    expect(home, 1);
  });

  testWidgets('home scenario: steps, bonuses, rooms and QR work end to end',
      (tester) async {
    viewport(tester);
    await tester.pumpWidget(
        const LocalFullDemo(locale: 'ru', themeMode: ThemeMode.light));
    await tester.pumpAndSettle();
    // Figma onboarding: three slides, language, welcome, then the methods.
    expect(find.text('Детство на максимум'), findsOneWidget);
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Начать'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите язык'), findsOneWidget);
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Войти или зарегистрироваться'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Войти по телефону'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('v2-phone')),
        KzPhoneMaskFormatter.format(previewPhone.substring(2)));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-phone-continue')));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('v2-password')), previewPassword);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
    await tester.pumpAndSettle();
    // After sign-in Figma shows "Всё готово!", then the child introduction.
    expect(find.text('Всё готово!'), findsOneWidget);
    await tester.tap(find.text('В парк!'));
    await tester.pumpAndSettle();
    // First run: the child introduction opens right after sign-in and
    // "Продолжить" leads to the first-steps list with the first step done.
    expect(find.text('Как зовут вашего героя?'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Амина');
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(find.text('Награда за все шаги'), findsOneWidget);
    expect(find.text('1 из 4'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('200'), findsOneWidget);
    expect(find.text('1 из 4'), findsOneWidget);

    // Bonuses: tile and pill open the screen, the button returns home.
    await tester.tap(find.text('Бонусы').first);
    await tester.pumpAndSettle();
    expect(find.text('Программа лояльности'), findsOneWidget);
    await tester.tap(find.text('На главную'));
    await tester.pumpAndSettle();
    expect(find.text('1 из 4'), findsOneWidget);

    // First steps: complete "park", see the result, balance and progress move.
    await tester.tap(find.text('Первые шаги'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Перейти').first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Шаг выполнен!'), findsOneWidget);
    expect(find.text('+30 бонусов · шаг 2 из 4'), findsOneWidget);
    await tester.tap(find.text('К следующему шагу'));
    await tester.pumpAndSettle();
    expect(find.text('2 из 4'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('230'), findsOneWidget);
    expect(find.text('2 из 4'), findsOneWidget);

    // QR button and booking bar.
    await tester.tap(find.bySemanticsLabel('QR'));
    await tester.pumpAndSettle();
    expect(find.text('QR-пропуск'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить бронирование'));
    await tester.pumpAndSettle();
    expect(find.text('Дата и гости'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Entry points into the Figma-generated info screens.
    await tester.ensureVisible(find.text('Аттракционы'));
    await tester.tap(find.text('Аттракционы'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ограничения указаны'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Меню кафе'));
    await tester.tap(find.text('Меню кафе'));
    await tester.pumpAndSettle();
    expect(find.text('Вторые блюда'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Профиль').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Мои заявки').first);
    await tester.tap(find.text('Мои заявки').first);
    await tester.pumpAndSettle();
    expect(
        find.textContaining('не подтверждённое бронирование'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
