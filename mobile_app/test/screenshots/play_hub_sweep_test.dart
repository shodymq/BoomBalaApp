// Play Hub acceptance sweep: every screen that renders offline at
// 320/390/430dp x 1.0/1.5/2.0 text x RU/KK x light/dark. Fails on overflow.
// Set --dart-define=PLAY_HUB_SHOTS=true to also write PNGs (SHOT_DIR).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/features/auth/presentation/pages/social_auth_gate_page.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/birthdays_page.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/branch_details_page.dart';
import 'package:star_kids_mobile/features/branches/presentation/pages/branch_selection_page.dart';
import 'package:star_kids_mobile/features/contacts/presentation/pages/contacts_map_page.dart';
import 'package:star_kids_mobile/features/menu/presentation/pages/menu_page.dart';
import 'package:star_kids_mobile/features/notifications/presentation/pages/notifications_page.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/profile_page.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/promotions_page.dart';
import 'package:star_kids_mobile/features/prices_rules/presentation/pages/prices_page.dart';
import 'package:star_kids_mobile/features/request_history/presentation/pages/request_history_page.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/request_page.dart';

import '../helpers/test_app_harness.dart';
import 'shot_support.dart';

final _pages = <String, Widget Function()>{
  'prices': () => const PricesPage(),
  'profile': () => const ProfilePage(),
  'promotions': () => const PromotionsPage(),
  'menu': () => const MenuPage(),
  'contacts': () => const ContactsMapPage(),
  'notifications': () => const NotificationsPage(),
  'branch_selection': () => const BranchSelectionPage(),
  'branch_details': () => const BranchDetailsPage(),
  'my_requests': () => const RequestHistoryPage(),
  'request_form': () => const RequestPage(),
  'onboarding': () => const OnboardingPage(),
  'tickets': () => const TicketsPage(),
  'auth_gate': () => const SocialAuthGatePage(),
  'birthdays': () => BirthdaysPage(packageRepository: _FakePackages()),
};

class _FakePackages implements BirthdayPackageRepository {
  @override
  Future<List<BirthdayPackage>> listPackages({String? branchId}) async =>
      const [
        BirthdayPackage(
          id: 'p1',
          name: 'Праздник без хлопот для большой и дружной компании',
          priceLabel: 'от 12 000 ₸',
          guestLabel: 'до 10 детей',
          description: 'Тестовый пакет для проверки переносов длинного текста.',
          highlights: ['Первый пункт', 'Второй пункт'],
          imagePath: 'assets/images/birthday_hero.jpg',
          isFeatured: true,
        ),
      ];
  @override
  Future<BirthdayPackage?> getPackageById(String packageId) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ServiceRegistry.selectedBranchController.selectBranch(
      defaultBranchId,
      selectedBranch: getBranchById(defaultBranchId),
    );
  });

  const sizes = {
    '320': Size(320, 640),
    '390': Size(390, 844),
    '430': Size(430, 932),
  };
  for (final entry in _pages.entries) {
    for (final size in sizes.entries) {
      for (final lang in ['ru', 'kk']) {
        for (final dark in [false, true]) {
          for (final scale in [1.0, 1.5, 2.0]) {
            final tag =
                '${entry.key}_${size.key}_${lang}_${dark ? 'dark' : 'light'}_x${(scale * 100).round()}';
            testWidgets(tag, (tester) async {
              tester.view.physicalSize = size.value;
              tester.view.devicePixelRatio = 1;
              tester.platformDispatcher.textScaleFactorTestValue = scale;
              tester.platformDispatcher.platformBrightnessTestValue =
                  dark ? Brightness.dark : Brightness.light;
              addTearDown(tester.view.reset);
              addTearDown(tester.platformDispatcher.clearAllTestValues);
              await tester.pumpWidget(
                buildTestApp(
                  locale: Locale(lang),
                  child: RepaintBoundary(key: shotKey, child: entry.value()),
                ),
              );
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 800));
              await tester.pump(const Duration(milliseconds: 800));
              if (const bool.fromEnvironment('PLAY_HUB_SHOTS')) {
                await shot(tester, tag);
              }
              // Pending timers from real network repos are expected; drain them.
              await tester.pump(const Duration(seconds: 6));
            });
          }
        }
      }
    }
  }
}
