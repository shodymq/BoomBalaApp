import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/figma_birthday.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/figma_request_form.dart';

import 'local_auth_fixture.dart';
import 'figma_auth_reference.dart';
import 'local_full_demo.dart';

class _NetworkGuard extends HttpOverrides {
  int requests = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    requests++;
    throw StateError('Network access is disabled in the local demo.');
  }
}

void main() {
  setUpAll(() async {
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
  });

  testWidgets(
      'auth reference gallery changes static frames and opens local tickets',
      (tester) async {
    final guard = _NetworkGuard();
    HttpOverrides.global = guard;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      HttpOverrides.global = null;
      tester.view.reset();
    });
    var back = false;
    var tickets = false;
    await tester.pumpWidget(MaterialApp(
      home: FigmaAuthReference(
          frame: 0, onBack: () => back = true, onTickets: () => tickets = true),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Детство на максимум'), findsOneWidget);
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Больше времени вместе'), findsOneWidget);
    await tester.tap(find.text('Далее'));
    await tester.pumpAndSettle();
    expect(find.text('Праздники, которые помнят'), findsOneWidget);
    await tester.tap(find.text('Начать'));
    expect(back, isTrue);

    await tester.pumpWidget(MaterialApp(
      home: FigmaAuthReference(
          key: const ValueKey('ticket-reference'),
          frame: 3,
          onBack: () => back = true,
          onTickets: () => tickets = true),
    ));
    await tester.pumpAndSettle();
    expect(find.text('QR появится после\nполучения билета'), findsOneWidget);
    await tester.tap(find.text('К билетам'));
    expect(tickets, isTrue);
    expect(guard.requests, 0);
  });

  testWidgets('KK dark Home opens each V1 section and returns', (tester) async {
    final guard = _NetworkGuard();
    HttpOverrides.global = guard;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      HttpOverrides.global = null;
      tester.view.reset();
    });

    await tester.pumpWidget(const LocalFullDemo(
        locale: 'kk', themeMode: ThemeMode.dark, firstRun: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Телефон арқылы кіру'));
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

    await tester.tap(find.bySemanticsLabel('Хабарландырулар'));
    await tester.pumpAndSettle();
    expect(find.text('Хабарландырулар'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Алима'), findsOneWidget);

    for (final item in [
      ('Мерекелер', 'Мерекелер'),
      ('Бағалар және касса', 'Кіру билеттері'),
      ('Бөлімшелер', 'Парк таңдаңыз'),
      ('Акциялар', 'Акциялар'),
      ('Отбасы', 'Менің отбасым'),
    ]) {
      final target = item.$1 == 'Мерекелер'
          ? find.byKey(const ValueKey('home-birthdays'))
          : find.text(item.$1).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.text(item.$2), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Алима'), findsOneWidget);
    }
    expect(guard.requests, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline demo signs in and opens real feature screens',
      (tester) async {
    final guard = _NetworkGuard();
    HttpOverrides.global = guard;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      HttpOverrides.global = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(const LocalFullDemo(firstRun: false));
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
    expect(find.text('Вход по номеру'), findsNothing);
    await tester.enterText(
        find.byKey(const ValueKey('v2-password')), previewWrongPassword);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Неверный номер или пароль.'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('v2-password')), previewPassword);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
    await tester.pumpAndSettle();
    expect(find.text('Алима'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Уведомления'));
    await tester.pumpAndSettle();
    expect(find.text('Уведомления'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Алима'), findsOneWidget);

    for (final item in [
      ('Цены и касса', 'Входные билеты'),
      ('Филиалы', 'Выберите парк'),
      ('Акции', 'Акции'),
      ('Семья', 'Моя семья'),
    ]) {
      await tester.ensureVisible(find.text(item.$1));
      await tester.tap(find.text(item.$1));
      await tester.pumpAndSettle();
      expect(find.text(item.$2), findsWidgets);
      await tester.tap(find.bySemanticsLabel('Назад'));
      await tester.pumpAndSettle();
      expect(find.text('Алима'), findsOneWidget);
    }

    await tester.ensureVisible(find.byKey(const ValueKey('home-birthdays')));
    await tester.tap(find.byKey(const ValueKey('home-birthdays')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сравнить пакеты'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('STAR PARTY'));
    await tester.pumpAndSettle();
    for (final label in ['38 430 ₸', '55 930 ₸', '80 430 ₸']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('Выходные'));
    await tester.pumpAndSettle();
    for (final label in ['54 900 ₸', '79 900 ₸', '114 900 ₸']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Продолжить со STAR'), findsOneWidget);
    await tester.tap(find.text('Продолжить со STAR'));
    await tester.pumpAndSettle();
    final selectedForm = tester.widget<FigmaBirthdayRequestForm>(
        find.byType(FigmaBirthdayRequestForm));
    expect(selectedForm.selectedPackage?.id, 'preview-star');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Будни'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    for (final fromOverview in [true, false]) {
      await tester.ensureVisible(find.byKey(const ValueKey('home-birthdays')));
      await tester.tap(find.byKey(const ValueKey('home-birthdays')));
      await tester.pumpAndSettle();
      for (final name in ['HAPPY', 'STAR', 'BOOM BALA']) {
        if (fromOverview) {
          await tester.ensureVisible(find.text(name).first);
          await tester.tap(find.text(name).first);
          await tester.pumpAndSettle();
        } else {
          await tester.tap(find.text('Сравнить пакеты'));
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(
            find.text(name == 'BOOM BALA' ? 'BOOM BALA PARTY' : '$name PARTY'));
        if (!fromOverview) {
          await tester.tap(find
              .text(name == 'BOOM BALA' ? 'BOOM BALA PARTY' : '$name PARTY'));
          await tester.pumpAndSettle();
        }
        final details = find.text('Что входит');
        await tester.ensureVisible(details.first);
        final index = ['HAPPY', 'STAR', 'BOOM BALA'].indexOf(name);
        await tester.tap(details.at(index));
        await tester.pumpAndSettle();
        final detail = tester
            .widget<FigmaBirthdayDetail>(find.byType(FigmaBirthdayDetail));
        expect(detail.package.id,
            ['preview-happy', 'preview-star', 'preview-boom'][index]);
        await tester.ensureVisible(find.text('Узнать о свободной дате'));
        await tester.tap(find.text('Узнать о свободной дате'));
        await tester.pumpAndSettle();
        final form = tester.widget<FigmaBirthdayRequestForm>(
            find.byType(FigmaBirthdayRequestForm));
        expect(form.selectedPackage?.id, detail.package.id);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        if (fromOverview) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        } else {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Алима'), findsOneWidget);
    }
    await tester.ensureVisible(find.byKey(const ValueKey('home-birthdays')));
    await tester.tap(find.byKey(const ValueKey('home-birthdays')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Комнаты'));
    await tester.tap(find.text('Комнаты'));
    await tester.pumpAndSettle();
    for (final room in ['Roblox', 'Ice', 'Magic', 'Rapunzel']) {
      await tester.ensureVisible(find.text('$room Room'));
      await tester.tap(find.text('$room Room'));
      await tester.pumpAndSettle();
      expect(find.text('Комната'), findsOneWidget);
      expect(
          find.text('Видео и бронирование недоступны в локальном просмотре.'),
          findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Назад'));
      await tester.pumpAndSettle();
      expect(find.text('Комнаты'), findsWidgets);
    }
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Алима'), findsOneWidget);
    await tester.tap(find.text('Профиль'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Айша');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('profile-delete-account')));
    await tester.tap(find.byKey(const ValueKey('profile-delete-account')));
    await tester.pumpAndSettle();
    expect(find.text('Удалить аккаунт?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('deletion-intro-request')));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('deletion-understood')));
    await tester.tap(find.byKey(const ValueKey('deletion-understood')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deletion-google')), findsNothing);
    expect(find.byKey(const ValueKey('deletion-password')), findsNothing);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    expect(find.text('Айша'), findsOneWidget);
    expect(guard.requests, 0);
    expect(tester.takeException(), isNull);
  });
}
