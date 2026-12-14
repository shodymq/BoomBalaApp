import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/play_hub_home_page.dart';
import 'package:star_kids_mobile/features/news/domain/news_item.dart';
import 'package:star_kids_mobile/features/news/domain/news_repository.dart';
import 'package:star_kids_mobile/features/news/presentation/controllers/news_feed_controller.dart';

import '../../helpers/test_app_harness.dart';
import '../../screenshots/shot_support.dart';

class _News implements NewsRepository {
  const _News(this.items);
  final List<NewsItem> items;
  @override
  Future<List<NewsItem>> listPromotedNews(
          {required int limit, required int offset}) async =>
      items;
  @override
  Future<List<NewsItem>> listNotificationHistory(
          {required int limit, required int offset}) async =>
      const [];
  @override
  Future<NewsItem> getNewsDetails(String newsId) async =>
      throw StateError('unused');
  @override
  Future<void> trackNewsEvent(
      {required String newsId, required NewsEventType eventType}) async {}
}

class _Kids implements ChildrenRepository {
  _Kids(this.kids);
  final List<Child> kids;
  @override
  Future<Result<List<Child>>> fetchChildren() async => Success(kids);
  @override
  Future<Result<Child>> createChild(
          {required String name,
          required DateTime birthDate,
          required ChildGender gender}) async =>
      const Failure<Child>('unused');
  @override
  Future<Result<Child>> updateChild(
          {required String childId,
          String? name,
          DateTime? birthDate,
          ChildGender? gender}) async =>
      const Failure<Child>('unused');
  @override
  Future<Result<void>> deleteChild(String childId) async =>
      const Failure<void>('unused');
}

final _promo = NewsItem(
  id: 'p1',
  title: 'Будни до 16:00',
  imageUrl: '',
  description: 'Специальные условия на дневные визиты',
  createdAt: DateTime(2026, 12, 1),
);

Future<void> _pump(
  WidgetTester tester, {
  List<NewsItem> promos = const [],
  List<Child> kids = const [],
  Locale locale = const Locale('ru'),
  Brightness brightness = Brightness.light,
  Size size = const Size(390, 844),
  double scale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.platformDispatcher.clearAllTestValues();
  });
  await tester.pumpWidget(buildTestApp(
    locale: locale,
    child: RepaintBoundary(
      key: shotKey,
      child: PlayHubHomePage(
        newsController: NewsFeedController(repository: _News(promos)),
        childrenController: ChildrenController(repository: _Kids(kids)),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(f, 150,
      scrollable: find.byType(Scrollable).first, maxScrolls: 40);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);
  setUp(() async {
    NewsFeedController.clearCache();
    SharedPreferences.setMockInitialValues({});
    await ServiceRegistry.selectedBranchController.selectBranch(
      defaultBranchId,
      selectedBranch: getBranchById(defaultBranchId),
    );
  });

  testWidgets('shows only real data: promo from the feed, children names',
      (tester) async {
    await _pump(tester, promos: [
      _promo
    ], kids: [
      Child(
          id: 'c1',
          name: 'Алия',
          birthDate: DateTime(2020, 1, 1),
          gender: ChildGender.female),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Будни до 16:00'), findsOneWidget);
    await _scrollTo(tester, find.byKey(const ValueKey('home-family-card')));
    expect(find.text('Алия'), findsOneWidget);
    expect(find.text('-20%'), findsNothing, reason: 'no hardcoded discount');
    for (final label in ['Главная', 'Цены', 'Праздники', 'Профиль']) {
      expect(find.text(label), findsWidgets, reason: 'tab $label');
    }
    // QR / tickets / wallet are not part of the MVP navigation.
    expect(find.text('QR'), findsNothing);
    expect(find.text('Билеты'), findsNothing);
  });

  testWidgets('no promos published: the offers block is hidden',
      (tester) async {
    await _pump(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-specials')), findsNothing);
    await _scrollTo(tester, find.byKey(const ValueKey('home-family-card')));
    expect(find.text('Добавить ребёнка'), findsOneWidget);
  });

  for (final size in const [Size(320, 640), Size(390, 844), Size(430, 932)]) {
    for (final scale in const [1.0, 1.5, 2.0]) {
      for (final locale in const [Locale('ru'), Locale('kk')]) {
        for (final dark in const [false, true]) {
          final tag =
              '${size.width.toInt()}x${size.height.toInt()} ${scale}x ${locale.languageCode} ${dark ? 'dark' : 'light'}';
          testWidgets('layout: $tag', (tester) async {
            await _pump(tester,
                promos: [_promo],
                kids: [
                  Child(
                      id: 'c1',
                      name: 'Алия',
                      birthDate: DateTime(2020, 1, 1),
                      gender: ChildGender.female),
                ],
                size: size,
                scale: scale,
                locale: locale,
                brightness: dark ? Brightness.dark : Brightness.light);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            // Every tab / tile target is at least 48dp tall.
            for (final k in ['home-bell', 'home-hero-cta', 'tile-prices']) {
              await _scrollTo(tester, find.byKey(ValueKey(k)));
              final box = tester.getSize(find.byKey(ValueKey(k)));
              expect(box.height, greaterThanOrEqualTo(48), reason: k);
            }
            if (const bool.fromEnvironment('PLAY_HUB_SHOTS')) {
              await shot(tester,
                  'home_${size.width.toInt()}_${scale}x_${locale.languageCode}_${dark ? 'dark' : 'light'}');
            }
          });
        }
      }
    }
  }
}
