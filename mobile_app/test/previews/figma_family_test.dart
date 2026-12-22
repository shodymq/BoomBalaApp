import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/contacts/domain/branch_contact_links.dart';
import 'package:star_kids_mobile/features/contacts/presentation/pages/contacts_map_page.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/notification_history_controller.dart';
import 'package:star_kids_mobile/features/notifications/presentation/pages/notifications_page.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/mobile_notifications_controller.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/figma_family.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/profile_page.dart';
import 'package:star_kids_mobile/core/settings/app_settings_controller.dart';

import 'local_profile_fixture.dart';
import 'local_discovery_fixture.dart';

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

  void viewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  testWidgets(
      'family validates consent, creates, edits and deletes through controller',
      (tester) async {
    viewport(tester);
    final repository = LocalChildrenRepository();
    final controller = ChildrenController(repository: repository);
    await controller.load();
    addTearDown(controller.dispose);
    await _show(tester, FigmaFamilyPage(controller: controller));
    await _capture(tester, 'family-empty');
    await tester.tap(find.text('Добавить ребёнка'));
    await tester.pumpAndSettle();
    await _capture(tester, 'child-add');
    await tester.tap(find.text('Добавить ребёнка').last);
    await tester.pumpAndSettle();
    expect(find.text('Имя обязательно.'), findsOneWidget);
    expect(find.text('Дата рождения обязательна.'), findsOneWidget);
    expect(repository.children, isEmpty);
    await tester.enterText(find.byType(TextField), 'Амина');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(InputDecorator).last);
    await tester.tap(find.byType(InputDecorator).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выбрать'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Девочка'));
    await tester.tap(find.text('Девочка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить ребёнка').last);
    await tester.pumpAndSettle();
    expect(find.text('Подтвердите согласие, чтобы добавить ребёнка.'),
        findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('guardian-consent')));
    await tester.tap(find.byKey(const ValueKey('guardian-consent')));
    await tester.tap(find.text('Добавить ребёнка').last);
    await tester.pumpAndSettle();
    expect(repository.children.single.name, 'Амина');
    expect(repository.children.single.gender, ChildGender.female);
    expect(controller.children.single.name, 'Амина');
  });

  testWidgets('child detail and edit use the current child', (tester) async {
    viewport(tester);
    final child = Child(
        id: 'child-1',
        name: 'Амина',
        birthDate: DateTime(2018, 5, 12),
        gender: ChildGender.unspecified);
    final controller = ChildrenController(
        repository: LocalChildrenRepository(initial: [child]));
    await controller.load();
    addTearDown(controller.dispose);
    await _show(
        tester, FigmaChildDetail(controller: controller, childId: child.id));
    await _capture(tester, 'child-detail');
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    expect(find.text('Амина'), findsOneWidget);
    await _capture(tester, 'child-edit');
    await tester.enterText(find.byType(TextField), 'Айша');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить').last);
    await tester.pumpAndSettle();
    expect(controller.children.single.name, 'Айша');
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Удалить'));
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить').last);
    await tester.pumpAndSettle();
    expect(controller.children, isEmpty);
  });

  testWidgets('profile opens family, edit and settings', (tester) async {
    viewport(tester);
    final profile = ProfileController(
        profileRepository: LocalProfileRepository(),
        requestHistoryRepository: LocalRequestHistoryRepository());
    final children = ChildrenController(repository: LocalChildrenRepository());
    final notifications = MobileNotificationsController(
        repository: LocalNotificationSettingsRepository());
    final settings = AppSettingsController(localStorage: LocalPreviewStorage());
    addTearDown(() {
      profile.dispose();
      children.dispose();
      notifications.dispose();
      settings.dispose();
    });
    await _show(
        tester,
        ProfilePage(
            controller: profile,
            childrenControllerOverride: children,
            notificationsController: notifications,
            settingsControllerOverride: settings));
    await _capture(tester, 'profile');
    await tester.tap(find.text('Редактировать'));
    await tester.pumpAndSettle();
    await _capture(tester, 'profile-edit');
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    await _capture(tester, 'settings');
    await tester.tap(find.text('Язык'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Қазақша'));
    await tester.pumpAndSettle();
    expect(settings.locale, 'kk');
    await tester.tap(find.text('Тема'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тёмная'));
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.dark);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Выйти из аккаунта'));
    await tester.pumpAndSettle();
    await _capture(tester, 'logout');
  });

  testWidgets('support and empty notifications render local actions',
      (tester) async {
    viewport(tester);
    var called = false;
    await _show(
        tester,
        FigmaContactsView(
          branch: branch,
          contacts: const BranchContactLinks(
              branchId: 'test-almaty',
              address: 'ул. Шолохова, 29',
              phone: '',
              whatsAppPhone: '+77000000000',
              mapUrl: '',
              routeLabel: ''),
          onBack: () {},
          onDetails: () => called = true,
          onWhatsApp: () => called = true,
          onManager: () => called = true,
        ));
    await _capture(tester, 'support');
    await tester.tap(find.text('Связаться с менеджером'));
    expect(called, isTrue);
    final notifications = NotificationHistoryController(
        repository: LocalNotificationHistoryRepository());
    addTearDown(notifications.dispose);
    await _show(tester, NotificationsPage(controller: notifications));
    await _capture(tester, 'notifications');
    expect(find.text('Пока ничего нового'), findsOneWidget);
  });
}

Future<void> _show(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'AuthRubik'),
    builder: (_, child) =>
        RepaintBoundary(key: const ValueKey('capture'), child: child!),
    home: child,
  ));
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
  await tester.pumpAndSettle();
  final previous = debugDisableShadows;
  debugDisableShadows = false;
  try {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')));
    void repaint(RenderObject object) {
      object.markNeedsPaint();
      object.visitChildren(repaint);
    }

    repaint(boundary);
    await tester.pump();
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
          defaultValue: '/tmp/boombala-family'));
      await dir.create(recursive: true);
      await File('${dir.path}/$name.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  } finally {
    debugDisableShadows = previous;
  }
}
