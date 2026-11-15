import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/v1/data/v1_data_source.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_birthdays_page.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_profile_page.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_promotions_page.dart';

import '../../helpers/test_app_harness.dart';
import 'v1_test_support.dart';

void main() {
  group('V1 birthdays states', () {
    testWidgets('loading', (tester) async {
      final completer = Completer<List<BirthdayPackage>>();
      await tester.pumpWidget(
        buildTestApp(
          child: V1BirthdaysPage(
            source: FakeV1DataSource(
              birthdayPackages: () => completer.future,
            ),
          ),
        ),
      );
      expect(find.text('Загружаем данные…'), findsOneWidget);
    });

    testWidgets('empty', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: V1BirthdaysPage(source: FakeV1DataSource()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Пакеты пока не добавлены'), findsOneWidget);
    });

    testWidgets('error', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: V1BirthdaysPage(
            source: FakeV1DataSource(
              birthdayPackages: () =>
                  Future<List<BirthdayPackage>>.error(StateError('error')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить данные'), findsOneWidget);
    });
  });

  group('V1 promotions states', () {
    testWidgets('loading', (tester) async {
      final completer = Completer<List<PromotionOffer>>();
      await tester.pumpWidget(
        buildTestApp(
          child: V1PromotionsPage(
            source: FakeV1DataSource(promotions: () => completer.future),
          ),
        ),
      );
      expect(find.text('Загружаем данные…'), findsOneWidget);
    });

    testWidgets('empty', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: V1PromotionsPage(source: FakeV1DataSource()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Акций пока нет'), findsOneWidget);
    });

    testWidgets('error', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: V1PromotionsPage(
            source: FakeV1DataSource(
              promotions: () =>
                  Future<List<PromotionOffer>>.error(StateError('error')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить данные'), findsOneWidget);
    });
  });

  group('V1 profile states', () {
    testWidgets('loading', (tester) async {
      final completer = Completer<V1ProfileData?>();
      await tester.pumpWidget(
        buildTestApp(
          child: V1ProfilePage(
            source: FakeV1DataSource(profile: () => completer.future),
          ),
        ),
      );
      expect(find.text('Загружаем данные…'), findsOneWidget);
    });

    testWidgets('empty', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: V1ProfilePage(source: FakeV1DataSource()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Профиль пока не заполнен'), findsOneWidget);
    });

    testWidgets('error', (tester) async {
      await tester.pumpWidget(
        buildTestApp(
          child: V1ProfilePage(
            source: FakeV1DataSource(
              profile: () =>
                  Future<V1ProfileData?>.error(StateError('error')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить данные'), findsOneWidget);
    });
  });
}
