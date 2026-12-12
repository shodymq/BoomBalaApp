// Renders each new Boom pose inside its real screen (RU/KK x 100%/130% text)
// and fails on layout overflow. Output: SHOT_DIR/<tag>_pose_<screen>_<lang>_x<scale>.png
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/birthdays_page.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';
import 'package:star_kids_mobile/features/onboarding/presentation/pages/onboarding_page.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_repository.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/promotions_page.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';

import '../helpers/test_app_harness.dart';
import 'shot_support.dart';

class _Packages implements BirthdayPackageRepository {
  @override
  Future<List<BirthdayPackage>> listPackages({String? branchId}) async =>
      const [
        BirthdayPackage(
          id: 'p1',
          name: 'Тестовый пакет',
          priceLabel: 'от 12 000 ₸',
          guestLabel: 'до 10 детей',
          description: 'Синтетический пакет для скриншота.',
          highlights: ['Первый пункт'],
          imagePath: 'assets/images/birthday_hero.jpg',
        ),
      ];
  @override
  Future<BirthdayPackage?> getPackageById(String packageId) async => null;
}

class _Promos implements PromotionRepository {
  @override
  Future<List<PromotionOffer>> listPromotions(String branchId) async => const [
        PromotionOffer(
          id: 'a',
          title: 'Тестовая акция',
          description: 'Синтетическое предложение для проверки карточки.',
          badgeLabel: 'QA',
          imagePath: 'assets/images/promo_hero.jpg',
          branchIds: [],
          ctaLabel: 'Подробнее',
        ),
      ];
}

class _NoTickets implements IssuedTicketRepository {
  @override
  Future<List<IssuedTicket>> listIssuedTickets() async => const [];
  @override
  Future<IssuedTicket> getIssuedTicket(String ticketId) async =>
      throw StateError('none');
  @override
  Future<String> getIssuedTicketQrPayload(String ticketId) async =>
      throw StateError('none');
}

final _screens = <String, Widget Function()>{
  'birthdays': () => BirthdaysPage(packageRepository: _Packages()),
  'promotions': () => PromotionsPage(promotionRepository: _Promos()),
  'tickets_empty': () => TicketsPage(repository: _NoTickets()),
  'onboarding': () => const OnboardingPage(),
};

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

  for (final e in _screens.entries) {
    for (final lang in ['ru', 'kk']) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('${e.key} $lang @$scale', (tester) async {
          tester.view.physicalSize = const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await tester.pumpWidget(buildTestApp(
            locale: Locale(lang),
            child: RepaintBoundary(key: shotKey, child: e.value()),
          ));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 800));
          await tester.pump(const Duration(milliseconds: 800));
          await shot(tester, 'pose_${e.key}_${lang}_x${(scale * 100).round()}');
          await tester.pump(const Duration(seconds: 6));
        });
      }
    }
  }
}
