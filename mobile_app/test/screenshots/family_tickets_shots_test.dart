// ignore_for_file: unused_element, unused_element_parameter
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/settings/app_settings_controller.dart';
import 'package:star_kids_mobile/core/storage/local_storage.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_permission_status.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_settings_repository.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/mobile_notifications_controller.dart';
import 'package:star_kids_mobile/features/passes/domain/pass.dart';
import 'package:star_kids_mobile/features/passes/domain/pass_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_update_payload.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/profile_page.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';
import '../helpers/test_app_harness.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'shot_support.dart';

const _profile = UserProfile(
  id: 'user-1',
  firstName: 'Алима',
  lastName: 'Серикова',
  email: 'alima@example.com',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final lang in ['ru', 'kk']) {
    testWidgets('profile with family $lang', (tester) async {
      tester.view.physicalSize = const Size(390, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = ProfileController(
        profileRepository: _FakeProfileRepository(profile: _profile),
        requestHistoryRepository:
            _FakeRequestHistoryRepository(items: const [], total: 0),
      );
      final children = ChildrenController(
        repository: _FakeChildrenRepository(children: [
          Child(
              id: 'c1',
              name: 'Алина',
              birthDate: DateTime(2020, 3, 14),
              gender: ChildGender.female),
          Child(
              id: 'c2',
              name: 'Нұрсұлтан',
              birthDate: DateTime(2017, 11, 2),
              gender: ChildGender.male),
        ]),
      );
      await tester.pumpWidget(buildTestApp(
        locale: Locale(lang),
        child: RepaintBoundary(
          key: shotKey,
          child: ProfilePage(
            controller: controller,
            notificationsController: MobileNotificationsController(
              repository: const _FakeNotificationSettingsRepository(
                  loadStatus: NotificationPermissionStatus.unknown),
            ),
            childrenControllerOverride: children,
            settingsControllerOverride:
                AppSettingsController(localStorage: LocalStorage()),
            appVersionOverride: '1.0.0',
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump(const Duration(milliseconds: 800));
      await shot(tester, 'profile_family_$lang');
      await tester.pump(const Duration(seconds: 6));
    });
  }

  for (final lang in ['ru', 'kk']) {
    testWidgets('tickets with data $lang', (tester) async {
      tester.view.physicalSize = const Size(390, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildTestApp(
        locale: Locale(lang),
        child: RepaintBoundary(
          key: shotKey,
          child: TicketsPage(
            repository: _FakeIssuedTicketRepository(tickets: [
              _ticket('1', 'BB-0001', 'Детский билет', DateTime(2026, 9, 2)),
              _ticket('3', 'BB-0003', 'Взрослый билет', DateTime(2026, 9, 5)),
            ]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await shot(tester, 'tickets_data_$lang');
    });
  }
}

class _FakeProfileRepository implements ProfileRepository {
  _FakeProfileRepository({this.profile, this.failWith});

  final UserProfile? profile;
  final String? failWith;

  @override
  Future<Result<UserProfile>> fetchProfile() async {
    if (failWith != null) return Failure<UserProfile>(failWith!);
    return Success<UserProfile>(profile!);
  }

  @override
  Future<Result<UserProfile>> updateProfile(
      ProfileUpdatePayload payload) async {
    return Success<UserProfile>(profile!);
  }

  @override
  Future<Result<UserProfile>> uploadAvatar({
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) async {
    return Success<UserProfile>(profile!);
  }

  @override
  Future<Result<void>> deleteAvatar() async {
    return const Success<void>(null);
  }
}

class _FakeRequestHistoryRepository implements RequestHistoryRepository {
  _FakeRequestHistoryRepository({required this.items, required this.total});

  final List<RequestHistoryItem> items;
  final int total;

  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async {
    return RequestHistoryFetchSuccess(items: items, total: total);
  }
}

class _FakeNotificationSettingsRepository
    implements NotificationSettingsRepository {
  const _FakeNotificationSettingsRepository({required this.loadStatus});

  final NotificationPermissionStatus loadStatus;

  @override
  Future<NotificationPermissionStatus> loadPermissionStatus() async =>
      loadStatus;

  @override
  Future<bool> openSystemSettings() async => true;

  @override
  Future<NotificationPermissionStatus> requestPermission() async => loadStatus;
}

class _FakeChildrenRepository implements ChildrenRepository {
  _FakeChildrenRepository({required this.children});
  final List<Child> children;

  @override
  Future<Result<List<Child>>> fetchChildren() async =>
      Success<List<Child>>(children);

  @override
  Future<Result<Child>> createChild({
    required String name,
    required DateTime birthDate,
    required ChildGender gender,
    String? childConsentVersion,
  }) async =>
      const Failure<Child>('not implemented');

  @override
  Future<Result<Child>> updateChild({
    required String childId,
    String? name,
    DateTime? birthDate,
    ChildGender? gender,
  }) async =>
      const Failure<Child>('not implemented');

  @override
  Future<Result<void>> deleteChild(String childId) async =>
      const Success<void>(null);
}

IssuedTicket _ticket(String id, String number, String title, DateTime visitDate,
    {String status = 'issued'}) {
  return IssuedTicket(
    ticketId: id,
    ticketNumber: number,
    ticketItemId: 'item-$id',
    title: title,
    branchId: 'main',
    branchName: 'Boom Bala — Main',
    visitDate: visitDate,
    priceTenge: 3700,
    status: status,
    issuedAt: DateTime(2026, 8, 31),
  );
}

class _FakeIssuedTicketRepository implements IssuedTicketRepository {
  _FakeIssuedTicketRepository(
      {this.tickets = const [], this.failFirst = false, this.failQr = false});

  final List<IssuedTicket> tickets;
  final bool failFirst;
  final bool failQr;
  String? requestedTicketId;
  String? requestedQrTicketId;
  var _listCalls = 0;

  @override
  Future<List<IssuedTicket>> listIssuedTickets() async {
    _listCalls += 1;
    if (failFirst && _listCalls == 1) {
      throw StateError('offline');
    }
    return List<IssuedTicket>.of(tickets);
  }

  @override
  Future<IssuedTicket> getIssuedTicket(String ticketId) async {
    requestedTicketId = ticketId;
    return tickets.firstWhere((ticket) => ticket.ticketId == ticketId);
  }

  @override
  Future<String> getIssuedTicketQrPayload(String ticketId) async {
    requestedQrTicketId = ticketId;
    if (failQr) throw StateError('QR unavailable');
    return 'bb_ticket:v1:$ticketId:backend-signature';
  }
}

class _FakePassRepository implements PassRepository {
  _FakePassRepository({this.planError});

  final String? planError;

  @override
  Future<Result<List<PassPlan>>> listPlans({String? branchId}) async {
    if (planError != null) return Failure<List<PassPlan>>(planError!);
    return const Success<List<PassPlan>>([]);
  }

  @override
  Future<Result<List<CustomerPass>>> listPasses() async =>
      const Success<List<CustomerPass>>([]);

  @override
  Future<Result<CustomerPass>> getPass(String passId) =>
      throw UnimplementedError();

  @override
  Future<Result<String>> getPassQrPayload(String passId) =>
      throw UnimplementedError();

  @override
  Future<Result<PassQuote>> quote({
    required String childId,
    required String passPlanId,
    required String branchId,
  }) =>
      throw UnimplementedError();

  @override
  Future<Result<PassPaymentStart>> startPayment({
    required String childId,
    required String passPlanId,
    required String branchId,
    required String idempotencyKey,
  }) =>
      throw UnimplementedError();
}
