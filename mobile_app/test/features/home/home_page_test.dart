import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';

import '../../previews/local_profile_fixture.dart';

void main() {
  testWidgets('A family load failure leaves Home usable after Back',
      (tester) async {
    final profile = ProfileController(
      profileRepository: LocalProfileRepository(),
      requestHistoryRepository: LocalRequestHistoryRepository(),
    );
    final children =
        ChildrenController(repository: _FailedChildrenRepository());
    addTearDown(profile.dispose);
    addTearDown(children.dispose);
    await tester.pumpWidget(MaterialApp(
      home: HomePage(profileController: profile, childrenController: children),
    ));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Семья'));
    await tester.tap(find.text('Семья'));
    await tester.pumpAndSettle();
    expect(find.text('Семья недоступна'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Цены и касса'), findsOneWidget);
  });

  testWidgets('Home strip opens only prices and birthdays', (tester) async {
    final profile = ProfileController(
      profileRepository: LocalProfileRepository(),
      requestHistoryRepository: LocalRequestHistoryRepository(),
    );
    addTearDown(profile.dispose);
    String? opened;
    await tester.pumpWidget(MaterialApp(
      home: HomePage(
        profileController: profile,
        onOpenPrices: () => opened = 'prices',
      ),
      onGenerateRoute: (settings) {
        opened = settings.name;
        return MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Destination')),
        );
      },
    ));
    await tester.pumpAndSettle();
    final artwork = find.byWidgetPredicate((widget) =>
        widget is Image &&
        widget.image is AssetImage &&
        (widget.image as AssetImage).assetName ==
            'assets/images/figma_home_scene.png');
    await tester.tap(artwork);
    await tester.pumpAndSettle();
    expect(opened, isNull);
    await tester.tap(find.bySemanticsLabel('Билеты').first);
    await tester.pumpAndSettle();
    expect(opened, 'prices');
    await tester.ensureVisible(find.bySemanticsLabel('Праздники').first);
    await tester.tap(find.bySemanticsLabel('Праздники').first);
    await tester.pumpAndSettle();
    expect(opened, AppRoutes.birthdays);
  });

  testWidgets('Home remains usable with empty or failed profile and history',
      (tester) async {
    for (final repository in [
      LocalProfileRepository()..profile = const UserProfile(id: 'empty'),
      _FailedProfileRepository(),
    ]) {
      final profile = ProfileController(
        profileRepository: repository,
        requestHistoryRepository: _FailedHistoryRepository(),
      );
      await tester.pumpWidget(MaterialApp(
        home: HomePage(profileController: profile, onOpenPrices: () {}),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Пользователь'), findsOneWidget);
      expect(find.text('Цены и касса'), findsOneWidget);
      expect(find.text('Билеты'), findsWidgets);
      if (repository is _FailedProfileRepository) {
        expect(profile.status, ProfileViewStatus.error);
      } else {
        expect(profile.requestsStatus, ProfileRequestsStatus.error);
      }
      await tester.pumpWidget(const SizedBox());
      profile.dispose();
      expect(tester.takeException(), isNull);
    }
  });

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
      (find.byKey(const ValueKey('home-birthdays')), AppRoutes.birthdays),
      (find.text('Цены и касса'), 'prices'),
      (find.text('Филиалы'), AppRoutes.branchSelection),
      (find.text('Акции'), AppRoutes.promotions),
    ]) {
      await tester.ensureVisible(item.$1);
      await tester.tap(item.$1);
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
    expect(find.text('Цены и касса'), findsOneWidget);
  });
}

class _FailedProfileRepository extends LocalProfileRepository {
  @override
  Future<Result<UserProfile>> fetchProfile() async =>
      const Failure('Профиль недоступен');
}

class _FailedChildrenRepository extends LocalChildrenRepository {
  @override
  Future<Result<List<Child>>> fetchChildren() async =>
      const Failure('Семья недоступна');
}

class _FailedHistoryRepository implements RequestHistoryRepository {
  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async =>
      const RequestHistoryFetchFailure('История недоступна');
}
