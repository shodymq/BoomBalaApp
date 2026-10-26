import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/v1/data/v1_fixture_data_source.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_home_page.dart';

import '../../helpers/test_app_harness.dart';
import 'v1_test_support.dart';

void main() {
  testWidgets('Home shows loading state while fixtures are pending', (
    tester,
  ) async {
    final completer = Completer<V1HomeFixture>();
    await tester.pumpWidget(
      buildTestApp(
        child: V1HomePage(
          source: FakeV1FixtureDataSource(home: () => completer.future),
        ),
      ),
    );

    expect(find.text('Загружаем данные…'), findsOneWidget);
  });

  testWidgets('Home shows empty state without fixture content', (tester) async {
    await tester.pumpWidget(
      buildTestApp(
        child: V1HomePage(
          source: FakeV1FixtureDataSource(
            home: () => Future.value(
              const V1HomeFixture(events: [], promotions: []),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
        find.text('Актуальных мероприятий и заявок пока нет'), findsOneWidget);
  });

  testWidgets('Home shows error state with retry', (tester) async {
    await tester.pumpWidget(
      buildTestApp(
        child: V1HomePage(
          source: FakeV1FixtureDataSource(
            home: () =>
                Future<V1HomeFixture>.error(StateError('fixture error')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Не удалось загрузить данные'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('Купить входной билет'), findsNothing);
    expect(find.text('Бонусы'), findsNothing);
  });
}
