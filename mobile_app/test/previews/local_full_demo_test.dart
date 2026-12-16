import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/figma_birthday.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/figma_request_form.dart';

import 'local_auth_fixture.dart';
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

  testWidgets('KK dark Home opens each V1 section and returns', (tester) async {
    final guard = _NetworkGuard();
    HttpOverrides.global = guard;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      HttpOverrides.global = null;
      tester.view.reset();
    });

    await tester.pumpWidget(
        const LocalFullDemo(locale: 'kk', themeMode: ThemeMode.dark));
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
      ('Пакеттерді салыстыру', 'Мерекелер'),
      ('Кіру бағалары', 'Кіру билеттері'),
      ('Бөлімшелер', 'Парк таңдаңыз'),
      ('Акциялар', 'Акциялар'),
      ('Отбасы', 'Менің отбасым'),
    ]) {
      await tester.ensureVisible(find.text(item.$1).last);
      await tester.tap(find.text(item.$1).last);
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

    await tester.pumpWidget(const LocalFullDemo());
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
      ('Цены на вход', 'Входные билеты'),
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

    for (final fromOverview in [true, false]) {
      await tester.ensureVisible(find.text('Сравнить пакеты'));
      await tester.tap(find.text('Сравнить пакеты'));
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
    await tester.ensureVisible(find.text('Сравнить пакеты'));
    await tester.tap(find.text('Сравнить пакеты'));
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
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    expect(find.text('Айша'), findsOneWidget);
    expect(guard.requests, 0);
    expect(tester.takeException(), isNull);
  });
}
