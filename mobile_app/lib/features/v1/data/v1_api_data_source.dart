import '../../../core/utils/result.dart';
import '../../birthdays/domain/birthday_package.dart';
import '../../birthdays/domain/birthday_package_repository.dart';
import '../../branches/domain/branch_option.dart';
import '../../branches/domain/branch_repository.dart';
import '../../home/domain/home_promotion.dart';
import '../../news/domain/news_item.dart';
import '../../news/domain/news_repository.dart';
import '../../profile/domain/profile_repository.dart';
import '../../profile/domain/user_profile.dart';
import '../../promotions/domain/promotion_offer.dart';
import '../../promotions/domain/promotion_repository.dart';
import '../../request_history/domain/request_history_repository.dart';
import '../../requests/domain/request_status.dart';
import '../../requests/domain/request_type.dart';
import 'v1_data_source.dart';

/// A failed server call. The screens show it as an error with a retry, never as an empty list.
class V1DataException implements Exception {
  const V1DataException(this.message);

  final String message;

  @override
  String toString() => 'V1DataException: $message';
}

/// Production V1 data: the existing FastAPI repositories, nothing invented on the device.
class ApiV1DataSource implements V1DataSource {
  const ApiV1DataSource({
    required this.branches,
    required this.packages,
    required this.promotions,
    required this.news,
    required this.requests,
    required this.profile,
    required this.selectedBranchId,
  });

  final BranchRepository branches;
  final BirthdayPackageRepository packages;
  final PromotionRepository promotions;
  final NewsRepository news;
  final RequestHistoryRepository requests;
  final ProfileRepository profile;
  final String Function() selectedBranchId;

  static const _newsLimit = 10;

  @override
  Future<List<BranchOption>> loadBranches() => branches.listBranches();

  @override
  Future<List<BirthdayPackage>> loadBirthdayPackages() async {
    // Packages are priced per branch; the list shows the branch the parent chose, never every branch at once.
    final branchId = selectedBranchId();
    if (branchId.isEmpty) return const [];
    return packages.listPackages(branchId: branchId);
  }

  @override
  Future<List<PromotionOffer>> loadPromotions() async {
    // Promotions are per branch. They belong to the branch the parent chose; without one there is nothing to show.
    final branchId = selectedBranchId();
    if (branchId.isEmpty) return const [];
    return promotions.listPromotions(branchId);
  }

  @override
  Future<V1HomeData> loadHome() async {
    final items = await news.listPromotedNews(limit: _newsLimit, offset: 0);
    final promotions = await loadPromotions();
    final upcoming = await _upcomingBirthdayRequest();
    return V1HomeData(
      events: items.map(_newsToHome).toList(growable: false),
      promotions: promotions,
      upcomingRequest: upcoming,
    );
  }

  @override
  Future<V1ProfileData?> loadProfile() async {
    final result = await profile.fetchProfile();
    final user = _unwrap(result, 'Профиль временно недоступен');
    return _profileToData(user);
  }

  Future<V1BirthdayRequestSummary?> _upcomingBirthdayRequest() async {
    final result = await requests.fetchMyRequests();
    if (result is RequestHistoryFetchUnauthenticated) return null;
    if (result is RequestHistoryFetchFailure) {
      throw V1DataException(result.message);
    }
    if (result is! RequestHistoryFetchSuccess) {
      throw const V1DataException('Заявки временно недоступны');
    }
    for (final item in result.items) {
      if (item.type != RequestType.birthdayRequest) continue;
      if (!_isActive(item.status)) continue;
      return V1BirthdayRequestSummary(
        childName: item.childName ?? '',
        packageName: item.package?.name ?? '',
        requestedDate: _formatDate(item.requestedDate),
        status: item.status.label,
      );
    }
    return null;
  }

  static bool _isActive(RequestStatus status) {
    return switch (status) {
      RequestStatus.completed ||
      RequestStatus.lost ||
      RequestStatus.closed =>
        false,
      _ => true,
    };
  }

  static T _unwrap<T>(Result<T> result, String message) {
    if (result is Success<T>) return result.data;
    throw V1DataException(message);
  }

  static HomePromotion _newsToHome(NewsItem item) {
    return HomePromotion(
      id: item.id,
      title: item.title,
      description: item.description ?? '',
      imagePath: item.imageUrl,
      badgeLabel: 'Новость',
    );
  }

  static V1ProfileData _profileToData(UserProfile user) {
    final name = user.fullName.trim();
    return V1ProfileData(
      name: name.isEmpty ? 'Ваш профиль' : name,
      phone: user.phone ?? '',
      branchLabel: '',
    );
  }

  static String _formatDate(DateTime? date) {
    if (date == null) return '';
    final d = date.day.toString().padLeft(2, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '$d.$m.${date.year}';
  }
}
