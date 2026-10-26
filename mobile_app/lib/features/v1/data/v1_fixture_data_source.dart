import '../../birthdays/domain/birthday_package.dart';
import '../../branches/domain/branch_option.dart';
import '../../promotions/domain/promotion_offer.dart';
import 'v1_fixture_contract.dart';
import 'v1_fixtures.dart';

export 'v1_fixture_contract.dart';

abstract interface class V1FixtureDataSource {
  Future<V1HomeFixture> loadHome();
  Future<List<BirthdayPackage>> loadBirthdayPackages();
  Future<List<PromotionOffer>> loadPromotions();
  Future<List<BranchOption>> loadBranches();
  Future<V1ProfileFixture?> loadProfile();
}

class LocalV1FixtureDataSource implements V1FixtureDataSource {
  const LocalV1FixtureDataSource();

  @override
  Future<V1HomeFixture> loadHome() async {
    return const V1HomeFixture(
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
  Future<V1ProfileFixture?> loadProfile() async {
    return v1ProfileFixture;
  }
}
