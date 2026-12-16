import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';

import '../../previews/local_profile_fixture.dart';

void main() {
  testWidgets('Home opens the five V1 sections and returns to Home',
      (tester) async {
    final profile = ProfileController(
      profileRepository: LocalProfileRepository(),
      requestHistoryRepository: LocalRequestHistoryRepository(),
    );
    final children = ChildrenController(repository: LocalChildrenRepository());
    addTearDown(profile.dispose);
    addTearDown(children.dispose);
    String? opened;
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        profileController: profile,
        childrenController: children,
        onOpenPrices: () => opened = 'prices',
      ),
      onGenerateRoute: (settings) {
        opened = settings.name;
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(body: Text('Destination')),
        );
      },
    ));
    await tester.pumpAndSettle();
    expect(find.text('Алима'), findsOneWidget);
    expect(find.text('Купить билет'), findsNothing);
    expect(find.text('Бонусы'), findsNothing);

    for (final item in [
      ('Сравнить пакеты', AppRoutes.birthdays),
      ('Цены на вход', 'prices'),
      ('Филиалы', AppRoutes.branchSelection),
      ('Акции', AppRoutes.promotions),
    ]) {
      await tester.ensureVisible(find.text(item.$1));
      await tester.tap(find.text(item.$1));
      await tester.pumpAndSettle();
      expect(opened, item.$2);
      if (item.$2 != 'prices') {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    }
    await tester.ensureVisible(find.text('Семья'));
    await tester.tap(find.text('Семья'));
    await tester.pumpAndSettle();
    expect(find.text('Моя семья'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Сравнить пакеты'), findsOneWidget);
  });
}
