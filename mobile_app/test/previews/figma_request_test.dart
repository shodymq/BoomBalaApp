import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/account_deletion/presentation/account_deletion_page.dart';
import 'package:star_kids_mobile/features/branches/presentation/controllers/selected_branch_controller.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/request_page.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/figma_request_form.dart';
import 'package:star_kids_mobile/features/requests/presentation/models/request_page_args.dart';

import 'local_demo_fixture.dart';
import 'local_birthday_fixture.dart';
import 'local_profile_fixture.dart';

void main() {
  setUpAll(() async {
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

  testWidgets('deletion intro opens the existing identity confirmation',
      (tester) async {
    _viewport(tester);
    await tester.pumpWidget(_captureApp(const AccountDeletionPage(
      hasPhoneIdentity: false,
      hasProviderIdentity: true,
      passwordAvailable: false,
      appleAvailable: false,
    )));
    await _capture(tester, 'delete');
    expect(find.text('Удалить аккаунт?'), findsOneWidget);
    expect(find.byKey(const ValueKey('deletion-understood')), findsNothing);
    await tester.tap(find.text('Запросить удаление'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deletion-understood')), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить аккаунт?'), findsOneWidget);
  });

  testWidgets('birthday form keeps date, guests and validates contact details',
      (tester) async {
    _viewport(tester);
    final branches = LocalBranchRepository();
    final selected = SelectedBranchController(
        localStorage: LocalDemoStorage(), branchRepository: branches);
    await selected.selectBranch(demoBranch.id, selectedBranch: demoBranch);
    final children = ChildrenController(repository: LocalChildrenRepository());
    final requests = LocalRequests();
    addTearDown(() {
      selected.dispose();
      children.dispose();
    });
    final now = DateTime.now();
    final date = DateTime(now.year, now.month + (now.day > 21 ? 1 : 0), 21);
    await tester.pumpWidget(_captureApp(RequestPage(
      args: RequestPageArgs(initialPreferredDate: date),
      data: RequestPageData(
          branches: branches,
          selectedBranch: selected,
          children: children,
          packages: LocalPackageRepository(),
          birthdays: requests,
          contacts: requests),
    )));
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.bySemanticsLabel('Уменьшить'));
      await tester.pump();
    }
    await _capture(tester, 'date-guests');
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.bySemanticsLabel('Увеличить'));
      await tester.pump();
    }
    expect(find.text('11'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Следующий месяц'));
    await tester.pump();
    await tester.tap(find.text('1').last);
    await tester.pump();
    await tester.tap(find.text('Отправить заявку'));
    await tester.pumpAndSettle();
    expect(requests.items, isEmpty);
    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, 'Алима');
    await tester.enterText(find.byType(TextFormField).at(1), '+77000000000');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отправить заявку'));
    await tester.pumpAndSettle();
    expect(requests.items, hasLength(1));
    expect(requests.items.single.guestCount, 11);
    expect(requests.items.single.requestedDate, isNotNull);
  });
  testWidgets('narrow calendar keeps package, date and guest count',
      (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    final branches = LocalBranchRepository();
    final selected = SelectedBranchController(
        localStorage: LocalDemoStorage(), branchRepository: branches);
    await selected.selectBranch(demoBranch.id, selectedBranch: demoBranch);
    final children = ChildrenController(repository: LocalChildrenRepository());
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      selected.dispose();
      children.dispose();
    });
    final requests = LocalRequests();
    final date =
        DateUtils.dateOnly(DateTime.now().add(const Duration(days: 7)));
    await tester.pumpWidget(_captureApp(RequestPage(
      args: RequestPageArgs(
          initialPackage: previewPackages[1], initialPreferredDate: date),
      data: RequestPageData(
          branches: branches,
          selectedBranch: selected,
          children: children,
          packages: LocalPackageRepository(),
          birthdays: requests,
          contacts: requests),
    )));
    await tester.pumpAndSettle();
    final form = tester.widget<FigmaBirthdayRequestForm>(
        find.byType(FigmaBirthdayRequestForm));
    final guests = int.parse(form.controller.guestCountController.text);
    await tester.ensureVisible(find.bySemanticsLabel('Увеличить'));
    await tester.tap(find.bySemanticsLabel('Увеличить'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.bySemanticsLabel('Следующий месяц'));
    await tester.tap(find.bySemanticsLabel('Следующий месяц'));
    await tester.pumpAndSettle();
    expect(form.controller.desiredDate, date);
    expect(form.controller.selectedPackageId, 'preview-star');
    expect(int.parse(form.controller.guestCountController.text), guests + 1);
    expect(requests.items, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'calendar shows date prices and local free slots for the selected package',
      (tester) async {
    _viewport(tester);
    final branches = LocalBranchRepository();
    final selected = SelectedBranchController(
        localStorage: LocalDemoStorage(), branchRepository: branches);
    await selected.selectBranch(demoBranch.id, selectedBranch: demoBranch);
    final children = ChildrenController(repository: LocalChildrenRepository());
    addTearDown(() {
      selected.dispose();
      children.dispose();
    });
    final requests = LocalRequests();
    final date =
        DateUtils.dateOnly(DateTime.now().add(const Duration(days: 7)));
    await tester.pumpWidget(_captureApp(RequestPage(
      args: RequestPageArgs(
          initialPackage: previewPackages[1], initialPreferredDate: date),
      data: RequestPageData(
        branches: branches,
        selectedBranch: selected,
        children: children,
        packages: LocalPackageRepository(),
        birthdays: requests,
        contacts: requests,
        calendarPrice: previewCalendarPrice,
        availability: LocalBirthdayAvailability(),
      ),
    )));
    await tester.pumpAndSettle();
    final price = previewCalendarPrice(date, previewPackages[1])!;
    expect(find.text(price.label), findsWidgets);
    expect(
        find.text('Свободных временных слотов: ${date.day % 5 == 0 ? 0 : 3}'),
        findsOneWidget);
    final form = tester.widget<FigmaBirthdayRequestForm>(
        find.byType(FigmaBirthdayRequestForm));
    await tester.ensureVisible(find.text('BOOM').last);
    await tester.tap(find.text('BOOM').last);
    await tester.pumpAndSettle();
    expect(form.controller.selectedPackageId, 'preview-boom');
    expect(form.controller.desiredDate, date);
    expect(find.text(previewCalendarPrice(date, previewPackages[2])!.label),
        findsWidgets);
    await tester.ensureVisible(find.bySemanticsLabel('Уменьшить'));
    await tester.tap(find.bySemanticsLabel('Уменьшить'));
    await tester.pumpAndSettle();
    expect(find.text('Подходит для 6 детей'), findsOneWidget);
    expect(requests.items, isEmpty);
  });
}

void _viewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _captureApp(Widget home) => MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('kk')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (_, child) =>
          RepaintBoundary(key: const ValueKey('capture'), child: child!),
      home: home,
    );

Future<void> _capture(WidgetTester tester, String name) async {
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory(const String.fromEnvironment('EVIDENCE_DIR',
        defaultValue: '/tmp/boombala-request'));
    await dir.create(recursive: true);
    await File('${dir.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
