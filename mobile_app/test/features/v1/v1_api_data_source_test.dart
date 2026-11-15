import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_repository.dart';
import 'package:star_kids_mobile/features/news/domain/news_item.dart';
import 'package:star_kids_mobile/features/news/domain/news_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_repository.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/request_status.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';
import 'package:star_kids_mobile/features/v1/data/v1_api_data_source.dart';
import 'package:star_kids_mobile/features/v1/data/v1_data_source.dart';

// Server-shaped values that are deliberately NOT the demo fixtures: if a screen shows them, the API was used.
const _branch = BranchOption(
  id: 'srv-branch-42',
  name: 'Серверный филиал',
  address: 'ул. Тестовая, 1',
  workingHours: '10:00-20:00',
  description: 'описание',
  phone: '+77001112233',
  whatsAppPhone: '+77001112233',
  heroImagePath: '',
  galleryImagePaths: [],
  facilities: [],
  shortLabel: 'Сервер',
);

class _Branches implements BranchRepository {
  _Branches(this.items);
  final List<BranchOption> items;
  @override
  Future<List<BranchOption>> listBranches() async => items;
  @override
  Future<BranchOption> getBranch(String branchIdOrSlug) async => items.first;
}

class _Packages implements BirthdayPackageRepository {
  @override
  Future<List<BirthdayPackage>> listPackages({String? branchId}) async => const [
        BirthdayPackage(
          id: 'srv-pkg-1',
          name: 'Серверный пакет',
          priceLabel: 'от 99 000 ₸',
          guestLabel: 'до 7 детей',
          description: 'd',
          highlights: [],
          imagePath: '',
        ),
      ];
  @override
  Future<BirthdayPackage?> getPackageById(String packageId) async => null;
}

class _Promotions implements PromotionRepository {
  final requestedBranches = <String>[];
  @override
  Future<List<PromotionOffer>> listPromotions(String branchId) async {
    requestedBranches.add(branchId);
    return const [
      PromotionOffer(
        id: 'srv-promo',
        title: 'Серверная акция',
        description: 'd',
        badgeLabel: 'Акция',
        imagePath: '',
        branchIds: [],
        ctaLabel: 'Смотреть',
      ),
    ];
  }
}

class _News implements NewsRepository {
  _News({this.fail = false});
  final bool fail;
  @override
  Future<List<NewsItem>> listPromotedNews({required int limit, required int offset}) async {
    if (fail) throw StateError('network');
    return [
      NewsItem(
        id: 'srv-news-7',
        title: 'Серверная новость',
        imageUrl: 'https://cdn.example.kz/n.jpg',
        createdAt: DateTime.utc(2026, 10, 1),
        description: 'текст',
      ),
    ];
  }

  @override
  Future<List<NewsItem>> listNotificationHistory({required int limit, required int offset}) async => const [];
  @override
  Future<NewsItem> getNewsDetails(String newsId) => throw UnimplementedError();
  @override
  Future<void> trackNewsEvent({required String newsId, required NewsEventType eventType}) async {}
}

class _Requests implements RequestHistoryRepository {
  _Requests(this.result);
  final RequestHistoryFetchResult result;
  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async => result;
}

class _Profile implements ProfileRepository {
  _Profile(this.result);
  final Result<UserProfile> result;
  @override
  Future<Result<UserProfile>> fetchProfile() async => result;
  @override
  Future<Result<UserProfile>> updateProfile(dynamic payload) => throw UnimplementedError();
  @override
  Future<Result<UserProfile>> uploadAvatar({required List<int> bytes, required String fileName, required String contentType}) =>
      throw UnimplementedError();
  @override
  Future<Result<void>> deleteAvatar() => throw UnimplementedError();
}

ApiV1DataSource _source({
  List<BranchOption> branches = const [_branch],
  RequestHistoryFetchResult requests = const RequestHistoryFetchUnauthenticated(),
  Result<UserProfile>? profile,
  bool newsFails = false,
  _Promotions? promotions,
  String selectedBranchId = 'srv-branch-42',
}) {
  return ApiV1DataSource(
    branches: _Branches(branches),
    packages: _Packages(),
    promotions: promotions ?? _Promotions(),
    news: _News(fail: newsFails),
    requests: _Requests(requests),
    profile: _Profile(profile ?? const Success(UserProfile(id: 'u-1', firstName: 'Айгерим', lastName: 'Серикова', phone: '+77001234567'))),
    selectedBranchId: () => selectedBranchId,
  );
}

void main() {
  test('promotions come from the branch the parent selected, not the first branch in the list', () async {
    final promotions = _Promotions();
    await _source(promotions: promotions, selectedBranchId: 'srv-branch-chosen').loadPromotions();
    expect(promotions.requestedBranches, ['srv-branch-chosen']);
  });

  test('no selected branch means no promotions, and no call to the server', () async {
    final promotions = _Promotions();
    final list = await _source(promotions: promotions, selectedBranchId: '').loadPromotions();
    expect(list, isEmpty);
    expect(promotions.requestedBranches, isEmpty);
  });

  test('home: news become events, promotions come from the selected branch, no fixture data appears', () async {
    final promotions = _Promotions();
    final home = await _source(promotions: promotions).loadHome();
    expect(home.events.single.title, 'Серверная новость');
    expect(home.events.single.imagePath, 'https://cdn.example.kz/n.jpg');
    expect(home.promotions.single.title, 'Серверная акция');
    expect(promotions.requestedBranches, ['srv-branch-42']);
    expect(home.upcomingRequest, isNull);
  });

  test('home: no selected branch means no promotions, not a made-up branch', () async {
    final promotions = _Promotions();
    final home = await _source(selectedBranchId: '', promotions: promotions).loadHome();
    expect(home.promotions, isEmpty);
    expect(promotions.requestedBranches, isEmpty);
  });

  test('home: the upcoming request is the first active birthday request from the server', () async {
    final home = await _source(
      requests: RequestHistoryFetchSuccess(total: 2, items: [
        RequestHistoryItem(
          id: 'done',
          type: RequestType.birthdayRequest,
          status: RequestStatus.completed,
          createdAt: DateTime.utc(2026, 9, 1),
        ),
        RequestHistoryItem(
          id: 'live',
          type: RequestType.birthdayRequest,
          status: RequestStatus.contacted,
          createdAt: DateTime.utc(2026, 10, 2),
          requestedDate: DateTime(2026, 11, 15),
          childName: 'Алина',
          package: const RequestHistoryPackageSummary(id: 'p', name: 'Серверный пакет'),
        ),
      ]),
    ).loadHome();
    final upcoming = home.upcomingRequest!;
    expect(upcoming.childName, 'Алина');
    expect(upcoming.packageName, 'Серверный пакет');
    expect(upcoming.requestedDate, '15.11.2026');
    expect(upcoming.status, RequestStatus.contacted.label);
  });

  test('a failing news call is an error, never an empty home', () async {
    expect(_source(newsFails: true).loadHome(), throwsA(isA<StateError>()));
  });

  test('a failing profile call is an error, never an empty profile', () async {
    await expectLater(
      _source(profile: const Failure<UserProfile>('down')).loadProfile(),
      throwsA(isA<V1DataException>()),
    );
  });

  test('profile: name and phone come from the server', () async {
    final profile = await _source().loadProfile();
    expect(profile!.name, 'Айгерим Серикова');
    expect(profile.phone, '+77001234567');
  });

  test('packages and branches are the server lists', () async {
    final source = _source();
    expect((await source.loadBirthdayPackages()).single.name, 'Серверный пакет');
    expect((await source.loadBranches()).single.id, 'srv-branch-42');
  });

  test('requests that need a session report unauthenticated as no upcoming request, not an error', () async {
    final home = await _source(requests: const RequestHistoryFetchUnauthenticated()).loadHome();
    expect(home.upcomingRequest, isNull);
  });

  test('a failed request history is an error, not an empty list', () async {
    await expectLater(
      _source(requests: const RequestHistoryFetchFailure('нет связи')).loadHome(),
      throwsA(isA<V1DataException>()),
    );
  });

  test('the source type is the V1 contract', () {
    expect(_source(), isA<V1DataSource>());
  });
}
