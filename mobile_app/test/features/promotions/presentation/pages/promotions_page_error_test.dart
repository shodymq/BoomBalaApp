import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_repository.dart';
import 'package:star_kids_mobile/features/promotions/presentation/pages/promotions_page.dart';

import '../../../../helpers/test_app_harness.dart';

class _OfflinePromotions implements PromotionRepository {
  @override
  Future<List<PromotionOffer>> listPromotions(String branchId) async =>
      throw StateError('offline');
}

class _NoPromotions implements PromotionRepository {
  @override
  Future<List<PromotionOffer>> listPromotions(String branchId) async =>
      const <PromotionOffer>[];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ServiceRegistry.selectedBranchController.selectBranch(
      defaultBranchId,
      selectedBranch: getBranchById(defaultBranchId),
    );
  });

  Future<void> pumpPage(WidgetTester tester, PromotionRepository repo) async {
    await tester.pumpWidget(
      buildTestApp(child: PromotionsPage(promotionRepository: repo)),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a failed promotions request shows the error state, not empty',
      (tester) async {
    await pumpPage(tester, _OfflinePromotions());
    expect(find.byKey(const ValueKey('promotions-error')), findsOneWidget);
    expect(find.text('Скоро появятся новые предложения'), findsNothing);
  });

  testWidgets('an empty promotions list still shows the empty state',
      (tester) async {
    await pumpPage(tester, _NoPromotions());
    expect(find.byKey(const ValueKey('promotions-error')), findsNothing);
    expect(find.text('Скоро появятся новые предложения'), findsOneWidget);
  });
}
