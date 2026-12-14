// ignore_for_file: unused_element, unused_element_parameter
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/news/domain/news_item.dart';
import 'package:star_kids_mobile/features/news/domain/news_repository.dart';
import 'package:star_kids_mobile/features/news/presentation/controllers/news_feed_controller.dart';
import 'package:star_kids_mobile/features/loyalty/domain/loyalty_account.dart';
import 'package:star_kids_mobile/features/loyalty/domain/loyalty_repository.dart';
import 'package:star_kids_mobile/features/loyalty/domain/loyalty_transaction.dart';
import 'package:star_kids_mobile/features/loyalty/presentation/controllers/loyalty_controller.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/request_history/presentation/controllers/request_history_controller.dart';
import 'package:star_kids_mobile/features/requests/domain/request_status.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/visits/domain/current_visit.dart';
import 'package:star_kids_mobile/features/visits/domain/current_visit_repository.dart';

import '../helpers/test_app_harness.dart';

import 'shot_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);
  setUp(() async {
    // These tests cover the enabled purchase flow (see online_payments_off_test.dart for V1).
    AppEnvironment.onlinePaymentsTestOverride = true;
    NewsFeedController.clearCache();
    SharedPreferences.setMockInitialValues({});
    await ServiceRegistry.selectedBranchController.selectBranch(defaultBranchId,
        selectedBranch: getBranchById(defaultBranchId));
  });

  testWidgets('home new family', (tester) async {
    await _pumpHome(tester,
        tickets: const [], childrenController: _childrenController(const []));
    await tester.pumpAndSettle();
    await shot(tester, 'home_new');
  });
  testWidgets('home active ticket', (tester) async {
    await _pumpHome(tester,
        tickets: [_ticket(id: 't1')],
        childrenController: _childrenController([
          Child(
              id: 'c1',
              name: 'Алиса',
              birthDate: DateTime(2020, 9, 20),
              gender: ChildGender.female)
        ]));
    await tester.pumpAndSettle();
    await shot(tester, 'home_ticket');
  });
  testWidgets('home checked in', (tester) async {
    await _pumpHome(tester,
        tickets: [_ticket(id: 't1')],
        childrenController: _childrenController(const []),
        currentVisitRepository: _FakeCurrentVisitRepository(
            currentVisit: CurrentVisit(
                visitId: 'v1',
                branchId: defaultBranchId,
                branchName: 'Boom Bala Алматы',
                status: 'active',
                startedAt: DateTime(2026, 9, 1, 12, 30))));
    await tester.pumpAndSettle();
    await shot(tester, 'home_checkedin');
  });
}

Future<void> _pumpHome(
  WidgetTester tester, {
  required List<IssuedTicket> tickets,
  required ChildrenController childrenController,
  DateTime Function()? nowProvider,
  List<RequestHistoryItem> requests = const [],
  RequestHistoryController? requestHistoryController,
  CurrentVisitRepository? currentVisitRepository,
  LoyaltyController? loyaltyController,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    buildTestApp(
      locale: const Locale(
        String.fromEnvironment('SHOT_LANG', defaultValue: 'ru'),
      ),
      child: RepaintBoundary(
          key: shotKey,
          child: HomePage(
            issuedTicketRepository: _FakeIssuedTicketRepository(tickets),
            childrenController: childrenController,
            newsController: NewsFeedController(
              repository: const _EmptyNewsRepository(),
            ),
            nowProvider: nowProvider ?? _fixedToday,
            requestHistoryController:
                requestHistoryController ?? _requestHistoryController(requests),
            currentVisitRepository: currentVisitRepository,
            loyaltyController: loyaltyController,
          )),
    ),
  );
  await tester.pump();
}

RequestHistoryController _requestHistoryController(
  List<RequestHistoryItem> items,
) {
  return RequestHistoryController(
    repository: _FakeRequestHistoryRepository(items),
  );
}

RequestHistoryItem _request({
  String id = 'request-1',
  RequestStatus status = RequestStatus.newRequest,
  String? childName = 'Алина',
  DateTime? requestedDate,
  RequestHistoryPackageSummary? package = const RequestHistoryPackageSummary(
    id: 'package-1',
    name: 'Праздник Spark',
  ),
}) {
  return RequestHistoryItem(
    id: id,
    type: RequestType.birthdayRequest,
    status: status,
    createdAt: DateTime(2026, 9, 1, 10),
    requestedDate: requestedDate,
    childName: childName,
    package: package,
  );
}

IssuedTicket _ticket({
  required String id,
  String? number,
  String status = 'issued',
  DateTime? visitDate,
  bool noVisitDate = false,
}) {
  return IssuedTicket(
    ticketId: id,
    ticketNumber: number ?? 'BB-0000000001',
    ticketItemId: 'kids_4_15',
    title: 'Детский билет',
    branchId: defaultBranchId,
    branchName: 'Boom Bala Алматы',
    visitDate: noVisitDate ? null : (visitDate ?? DateTime(2026, 9, 5)),
    priceTenge: 3700,
    status: status,
    issuedAt: DateTime(2026, 9, 1),
  );
}

DateTime _fixedToday() => DateTime(2026, 9, 1, 12);

ChildrenController _childrenController(List<Child> children) {
  return ChildrenController(
    repository: _FakeChildrenRepository(Success(children)),
  );
}

ChildrenController _childrenControllerFailure() {
  return ChildrenController(
    repository: _FakeChildrenRepository(
      const Failure<List<Child>>('Не удалось загрузить детей.'),
    ),
  );
}

LoyaltyController _loyaltyController(Result<LoyaltyAccount> result) {
  return LoyaltyController(repository: _FakeLoyaltyRepository(result));
}

class _FakeIssuedTicketRepository implements IssuedTicketRepository {
  _FakeIssuedTicketRepository(this.tickets);

  final List<IssuedTicket> tickets;

  @override
  Future<List<IssuedTicket>> listIssuedTickets() async => tickets;

  @override
  Future<IssuedTicket> getIssuedTicket(String ticketId) async =>
      tickets.firstWhere((ticket) => ticket.ticketId == ticketId);

  @override
  Future<String> getIssuedTicketQrPayload(String ticketId) async =>
      'bb_ticket:v1:$ticketId:signed';
}

class _FakeChildrenRepository implements ChildrenRepository {
  _FakeChildrenRepository(this.result);

  final Result<List<Child>> result;

  @override
  Future<Result<List<Child>>> fetchChildren() async => result;

  @override
  Future<Result<Child>> createChild({
    required String name,
    required DateTime birthDate,
    required ChildGender gender,
    String? childConsentVersion,
  }) async =>
      const Failure<Child>('Not used in Home tests.');

  @override
  Future<Result<Child>> updateChild({
    required String childId,
    String? name,
    DateTime? birthDate,
    ChildGender? gender,
  }) async =>
      const Failure<Child>('Not used in Home tests.');

  @override
  Future<Result<void>> deleteChild(String childId) async =>
      const Failure<void>('Not used in Home tests.');
}

class _FakeRequestHistoryRepository implements RequestHistoryRepository {
  _FakeRequestHistoryRepository(this.items) : _failure = false;

  _FakeRequestHistoryRepository.failure()
      : items = const [],
        _failure = true;

  final List<RequestHistoryItem> items;
  final bool _failure;

  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async {
    if (_failure) {
      return const RequestHistoryFetchFailure('Не удалось загрузить заявки.');
    }
    return RequestHistoryFetchSuccess(items: items, total: items.length);
  }
}

class _FakeLoyaltyRepository implements LoyaltyRepository {
  _FakeLoyaltyRepository(this.accountResult);

  final Result<LoyaltyAccount> accountResult;

  @override
  Future<Result<LoyaltyAccount>> fetchAccount() async => accountResult;

  @override
  Future<Result<List<LoyaltyTransaction>>> fetchTransactions({
    int limit = 20,
    int offset = 0,
  }) async =>
      const Success<List<LoyaltyTransaction>>([]);
}

class _FakeCurrentVisitRepository implements CurrentVisitRepository {
  _FakeCurrentVisitRepository({
    this.history,
    this.currentVisit,
    this.failHistory = false,
  });

  final VisitHistory? history;
  final CurrentVisit? currentVisit;
  final bool failHistory;

  @override
  Future<CurrentVisit?> getCurrentVisit() async => currentVisit;

  @override
  Future<VisitHistory> getVisitHistory() async {
    if (failHistory) {
      throw StateError('Visit history unavailable.');
    }
    return history ??
        const VisitHistory(
          visitCount: 0,
          firstVisitAt: null,
          lastVisitAt: null,
          items: [],
        );
  }
}

class _EmptyNewsRepository implements NewsRepository {
  const _EmptyNewsRepository();

  @override
  Future<NewsItem> getNewsDetails(String newsId) async =>
      throw StateError('No news in Home tests.');

  @override
  Future<List<NewsItem>> listNotificationHistory({
    required int limit,
    required int offset,
  }) async =>
      const [];

  @override
  Future<List<NewsItem>> listPromotedNews({
    required int limit,
    required int offset,
  }) async =>
      const [];

  @override
  Future<void> trackNewsEvent({
    required String newsId,
    required NewsEventType eventType,
  }) async {}
}
