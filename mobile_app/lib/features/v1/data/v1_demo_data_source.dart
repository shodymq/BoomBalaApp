import '../../birthdays/domain/birthday_package.dart';
import '../../branches/domain/branch_option.dart';
import '../../promotions/domain/promotion_offer.dart';
import 'v1_data_source.dart';
import 'v1_demo_fixtures.dart';

/// DEVELOPMENT AND TEST ONLY. Never used in a release build or against a real backend: see
/// `AppEnvironment.demoDataAllowed` and `V1DataSourceResolver`.
class V1DemoDataSource implements V1DataSource {
  const V1DemoDataSource();

  @override
  Future<V1HomeData> loadHome() async {
    return const V1HomeData(
      events: v1HomeFixtureEvents,
      promotions: v1PromotionFixtureOffers,
      upcomingRequest: v1UpcomingBirthdayRequestFixture,
    );
  }

  @override
  Future<List<BirthdayPackage>> loadBirthdayPackages() async {
    return v1BirthdayFixturePackages;
  }

  @override
  Future<List<PromotionOffer>> loadPromotions() async {
    return v1PromotionFixtureOffers;
  }

  @override
  Future<List<BranchOption>> loadBranches() async {
    return v1BranchFixtureOptions;
  }

  @override
  Future<V1ProfileData?> loadProfile() async {
    return v1ProfileFixture;
  }
}
