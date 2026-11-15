import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/availability/data/api_availability_repository.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_repository.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_update_payload.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_payload.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_submission.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_birthday_request_page.dart';

import '../../helpers/test_app_harness.dart';

const _branch = BranchOption(
  id: 'srv-branch-1',
  name: 'Серверный филиал',
  address: '',
  workingHours: '',
  description: '',
  phone: '',
  whatsAppPhone: '',
  heroImagePath: '',
  galleryImagePaths: [],
  facilities: [],
  shortLabel: '',
);

const _package = BirthdayPackage(
  id: 'srv-pkg-1',
  name: 'Серверный пакет',
  priceLabel: 'от 99 000 ₸',
  guestLabel: '',
  description: '',
  highlights: [],
  imagePath: '',
);

final _child = Child(
  id: 'srv-child-1',
  name: 'Алина',
  birthDate: DateTime(2019, 5, 1),
  gender: ChildGender.female,
);

class _Branches implements BranchRepository {
  @override
  Future<List<BranchOption>> listBranches() async => const [_branch];
  @override
  Future<BranchOption> getBranch(String branchIdOrSlug) async => _branch;
}

class _Packages implements BirthdayPackageRepository {
  @override
  Future<List<BirthdayPackage>> listPackages({String? branchId}) async => const [_package];
  @override
  Future<BirthdayPackage?> getPackageById(String packageId) async => _package;
}

class _Children implements ChildrenRepository {
  _Children({List<Child>? items}) : items = items ?? [_child];
  final List<Child> items;
  @override
  Future<Result<List<Child>>> fetchChildren() async => Success(items);
  @override
  Future<Result<Child>> createChild({required String name, required DateTime birthDate, required ChildGender gender}) async =>
      Success(Child(id: 'new', name: name, birthDate: birthDate, gender: gender));
  @override
  Future<Result<Child>> updateChild({required String childId, String? name, DateTime? birthDate, ChildGender? gender}) =>
      throw UnimplementedError();
  @override
  Future<Result<void>> deleteChild(String childId) => throw UnimplementedError();
}

class _Profile implements ProfileRepository {
  @override
  Future<Result<UserProfile>> fetchProfile() async =>
      const Success(UserProfile(id: 'u-1', firstName: 'Айгерим', lastName: 'Серикова', phone: '+77001234567'));
  @override
  Future<Result<UserProfile>> updateProfile(ProfileUpdatePayload payload) => throw UnimplementedError();
  @override
  Future<Result<UserProfile>> uploadAvatar({required List<int> bytes, required String fileName, required String contentType}) =>
      throw UnimplementedError();
  @override
  Future<Result<void>> deleteAvatar() => throw UnimplementedError();
}

class _Requests implements BirthdayRequestRepository {
  _Requests(this.results);
  final List<Result<BirthdayRequestSubmission>> results;
  final sent = <BirthdayRequestPayload>[];

  @override
  Future<Result<BirthdayRequestSubmission>> submitBirthdayRequest(BirthdayRequestPayload payload) async {
    sent.add(payload);
    return results[sent.length - 1];
  }
}

final _ok = Success(BirthdayRequestSubmission(
  requestId: 'req-1',
  submittedAt: DateTime.utc(2099, 5, 1),
  nextStep: 'manager_call',
));

V1RequestDeps _deps({_Requests? requests, List<Child>? children, String selectedBranchId = 'srv-branch-42'}) =>
    V1RequestDeps(
      branches: _Branches(),
      packages: _Packages(),
      children: _Children(items: children),
      requests: requests ?? _Requests([_ok]),
      profile: _Profile(),
      availability: ApiAvailabilityRepository(apiClient: ApiClient(baseUrl: 'http://127.0.0.1:1/api/v1')),
      selectedBranchId: () => selectedBranchId,
    );

Future<void> _pumpPage(WidgetTester tester, V1RequestDeps deps) async {
  await tester.pumpWidget(buildTestApp(
    child: V1BirthdayRequestPage(
      deps: deps,
      initialPackage: _package,
      today: DateTime(2099, 5, 1),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Scrolls the screen to a control (the form is a lazy ListView) and taps it.
Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// Picks today in the Material date picker (the default selection) and confirms it, in the app's locale.
Future<void> _pickToday(WidgetTester tester) async {
  await _tapText(tester, 'Выбрать дату');
  final context = tester.element(find.byType(Scaffold).first);
  await tester.tap(find.text(MaterialLocalizations.of(context).okButtonLabel));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('no date: the request is not sent and the parent is asked for a date', (tester) async {
    final requests = _Requests([_ok]);
    await _pumpPage(tester, _deps(requests: requests));

    await _tapText(tester, 'Отправить заявку');

    expect(find.text('Выберите дату праздника'), findsOneWidget);
    expect(requests.sent, isEmpty);
  });

  testWidgets('a complete request sends the server fields only: child, package, date, idempotency key', (tester) async {
    final requests = _Requests([_ok]);
    await _pumpPage(tester, _deps(requests: requests));

    await _pickToday(tester);
    await _tapText(tester, 'Отправить заявку');

    expect(requests.sent, hasLength(1));
    final payload = requests.sent.single;
    expect(payload.branchId, 'srv-branch-1');
    expect(payload.childId, 'srv-child-1');
    expect(payload.packageId, 'srv-pkg-1');
    expect(payload.phone, '+77001234567');
    expect(payload.preferredDate, DateTime(2099, 5, 1));
    expect(payload.idempotencyKey, isNotEmpty);
    expect(find.text('Заявка принята'), findsOneWidget);
    // Slot and room are not part of the lead contract yet: nothing about them is sent.
    expect(payload.comment, isNull);
  });

  testWidgets('a failed send keeps the form and reuses the same idempotency key on retry', (tester) async {
    final requests = _Requests([
      const Failure<BirthdayRequestSubmission>('нет связи'),
      _ok,
    ]);
    await _pumpPage(tester, _deps(requests: requests));

    await _pickToday(tester);
    await _tapText(tester, 'Отправить заявку');

    expect(find.text('нет связи'), findsOneWidget);
    expect(find.text('Отправить заявку'), findsOneWidget);

    await _tapText(tester, 'Отправить заявку');

    expect(requests.sent, hasLength(2));
    expect(requests.sent[1].idempotencyKey, requests.sent[0].idempotencyKey);
    expect(find.text('Заявка принята'), findsOneWidget);
  });

  testWidgets('without children the parent adds one before a request can be sent', (tester) async {
    await _pumpPage(tester, _deps(children: const []));

    expect(find.text('Добавьте ребёнка, чтобы отправить заявку'), findsOneWidget);
    expect(find.text('Именинник'), findsNothing);
  });

  testWidgets('the request screen never says it is a local draft', (tester) async {
    await _pumpPage(tester, _deps());
    expect(find.textContaining('локальный черновик'), findsNothing);
    await tester.scrollUntilVisible(find.textContaining('не бронирует'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('не бронирует'), findsOneWidget);
  });
}
