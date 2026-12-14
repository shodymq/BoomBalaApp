import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';
import 'package:star_kids_mobile/features/requests/presentation/models/request_page_args.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/request_page.dart';

import '../../../../helpers/test_app_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
      'shows an unavailable notice and no form when request forms are off',
      (WidgetTester tester) async {
    AppEnvironment.requestFormsTestOverride = false;
    addTearDown(() => AppEnvironment.requestFormsTestOverride = null);

    for (final type in [RequestType.birthdayRequest, RequestType.contact]) {
      await tester.pumpWidget(
        buildTestApp(
          child: RequestPage(args: RequestPageArgs(initialType: type)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.textContaining('Онлайн-заявки скоро появятся'), findsOneWidget);
      expect(find.text('Отправить заявку'), findsNothing);
      expect(find.text('Отправить запрос'), findsNothing);
    }
  });

  testWidgets('renders contact request form when contact type is selected',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      buildTestApp(
        child: const RequestPage(
          args: RequestPageArgs(initialType: RequestType.contact),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Менеджеру'), findsWidgets);
    expect(find.textContaining('Короткий запрос'), findsOneWidget);
    expect(find.textContaining('без переписок.'), findsOneWidget);
    expect(find.text('Отправить запрос'), findsOneWidget);
    expect(find.text('Пакет праздника'), findsNothing);
  });

  testWidgets('birthday request form does not render contact fields',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      buildTestApp(
        child: const RequestPage(
          args: RequestPageArgs(
            initialType: RequestType.birthdayRequest,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Пакет'), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('request-info-not-booking')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('request-info-time')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('request-info-not-booking')), findsOneWidget);
    expect(find.textContaining('Время согласует менеджер'), findsOneWidget);
    expect(find.text('Отправить заявку'), findsOneWidget);

    expect(find.textContaining('Короткий запрос'), findsNothing);
    expect(find.text('Отправить запрос'), findsNothing);
  });

  testWidgets('child module off: no child field, form still complete',
      (WidgetTester tester) async {
    AppEnvironment.childProfilesTestOverride = false;
    addTearDown(() => AppEnvironment.childProfilesTestOverride = null);
    await tester.pumpWidget(
      buildTestApp(
        locale: const Locale('kk'),
        child: const RequestPage(
          args: RequestPageArgs(initialType: RequestType.birthdayRequest),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('request-child')), findsNothing);
    expect(find.byKey(const ValueKey('request-branch')), findsOneWidget);
    expect(find.byKey(const ValueKey('request-package')), findsOneWidget);
    expect(find.byKey(const ValueKey('request-date')), findsOneWidget);
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('request-info-not-booking')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('request-name')), findsOneWidget);
    expect(find.text('Уақытты менеджер келіседі'), findsOneWidget);
  });

  testWidgets('shows contact context and prefilled message when provided',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      buildTestApp(
        child: const RequestPage(
          args: RequestPageArgs(
            initialType: RequestType.contact,
            initialContactContextLabel: 'Филиал: Star Kids Main',
            initialContactMessage:
                'Интересует филиал Star Kids Main. Нужна помощь по маршруту.',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Филиал: Star Kids Main'), findsOneWidget);
    expect(
      find.textContaining('Запрос уйдёт менеджеру по выбранному филиалу'),
      findsOneWidget,
    );
  });
}
