import '../../home/domain/home_promotion.dart';
import '../../promotions/domain/promotion_offer.dart';

class V1BirthdayRequestSummary {
  const V1BirthdayRequestSummary({
    required this.childName,
    required this.packageName,
    required this.requestedDate,
    required this.status,
  });

  final String childName;
  final String packageName;
  final String requestedDate;
  final String status;
}

class V1HomeFixture {
  const V1HomeFixture({
    required this.events,
    required this.promotions,
    this.upcomingRequest,
  });

  final List<HomePromotion> events;
  final List<PromotionOffer> promotions;
  final V1BirthdayRequestSummary? upcomingRequest;
}

class V1ProfileFixture {
  const V1ProfileFixture({
    required this.name,
    required this.phone,
    required this.branchLabel,
  });

  final String name;
  final String phone;
  final String branchLabel;
}
