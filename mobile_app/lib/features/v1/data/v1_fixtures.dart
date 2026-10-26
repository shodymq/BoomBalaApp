import '../../birthdays/data/birthday_package_seed_data.dart';
import '../../branches/data/branch_seed_data.dart';
import '../../home/data/home_promotion_seed_data.dart';
import '../../promotions/data/promotion_seed_data.dart';
import 'v1_fixture_contract.dart';

const v1HomeFixtureEvents = homePromotionSeedData;
const v1PromotionFixtureOffers = promotionSeedData;
const v1BirthdayFixturePackages = birthdayPackageSeedData;
const v1BranchFixtureOptions = branchSeedData;

const v1UpcomingBirthdayRequestFixture = V1BirthdayRequestSummary(
  childName: 'Алина',
  packageName: 'MAGIC PARTY',
  requestedDate: '20 сентября',
  status: 'Заявка на связи',
);

const v1ProfileFixture = V1ProfileFixture(
  name: 'Семья Boom Bala',
  phone: '+7 700 000 00 00',
  branchLabel: 'Филиал пока не выбран',
);
