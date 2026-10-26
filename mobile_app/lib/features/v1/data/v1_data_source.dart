import '../../birthdays/domain/birthday_package.dart';
import '../../branches/domain/branch_option.dart';
import '../../promotions/domain/promotion_offer.dart';
import 'v1_data_models.dart';

export 'v1_data_models.dart';

/// Everything the V1 screens read. The production implementation is `ApiV1DataSource` (real FastAPI through the
/// existing repositories). Implementations must never invent data: an error is thrown, and an empty list means
/// "the server has nothing", not "the request failed".
abstract interface class V1DataSource {
  Future<V1HomeData> loadHome();
  Future<List<BirthdayPackage>> loadBirthdayPackages();
  Future<List<PromotionOffer>> loadPromotions();
  Future<List<BranchOption>> loadBranches();
  Future<V1ProfileData?> loadProfile();
}
