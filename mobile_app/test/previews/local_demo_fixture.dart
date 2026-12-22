import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_repository.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_payload.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_availability.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_submission.dart';
import 'package:star_kids_mobile/features/requests/domain/contact_request_payload.dart';
import 'package:star_kids_mobile/features/requests/domain/contact_request_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/contact_request_submission.dart';
import 'package:star_kids_mobile/features/requests/domain/request_status.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';

import 'local_birthday_fixture.dart';
import 'local_profile_fixture.dart';

const demoBranch = BranchOption(
  id: 'test-almaty',
  name: 'Демо-парк',
  shortLabel: 'Локальный филиал',
  address: 'Тестовый адрес, 1',
  workingHours: '10:00–20:00',
  description: 'Вымышленный филиал для локального просмотра.',
  phone: '+77000000000',
  whatsAppPhone: '+77000000000',
  heroImagePath: '',
  galleryImagePaths: [],
  facilities: [],
);

class LocalBranchRepository implements BranchRepository {
  @override
  Future<List<BranchOption>> listBranches() async => const [demoBranch];

  @override
  Future<BranchOption> getBranch(String branchIdOrSlug) async {
    if (branchIdOrSlug != demoBranch.id) throw StateError('Филиал не найден.');
    return demoBranch;
  }
}

class LocalPackageRepository implements BirthdayPackageRepository {
  @override
  Future<List<BirthdayPackage>> listPackages({String? branchId}) async =>
      branchId == null || branchId == demoBranch.id
          ? previewPackages
          : const [];

  @override
  Future<BirthdayPackage?> getPackageById(String packageId) async =>
      previewPackages.where((p) => p.id == packageId).firstOrNull;
}

class LocalBirthdayAvailability implements BirthdayAvailabilityRepository {
  @override
  Future<Map<DateTime, int>> freeSlotsByDay(
      String branchId, DateTime month) async {
    if (branchId != demoBranch.id) return {};
    final days = DateTime(month.year, month.month + 1, 0).day;
    return {
      for (var day = 1; day <= days; day++)
        DateTime(month.year, month.month, day): day % 5 == 0 ? 0 : 3,
    };
  }
}

class LocalDemoStorage extends LocalPreviewStorage {
  String? branchId;

  @override
  Future<String?> readPreferredBranch() async => branchId;

  @override
  Future<void> savePreferredBranch(String id) async => branchId = id;
}

class LocalRequests
    implements
        BirthdayRequestRepository,
        ContactRequestRepository,
        RequestHistoryRepository {
  final items = <RequestHistoryItem>[];

  @override
  Future<Result<BirthdayRequestSubmission>> submitBirthdayRequest(
      BirthdayRequestPayload payload) async {
    final id = 'local-${items.length + 1}';
    final now = DateTime.now();
    final package =
        previewPackages.where((p) => p.id == payload.packageId).firstOrNull;
    items.insert(
        0,
        RequestHistoryItem(
          id: id,
          type: RequestType.birthdayRequest,
          status: RequestStatus.newRequest,
          createdAt: now,
          requestedDate: payload.preferredDate,
          guestCount: payload.guestCount,
          notes: payload.comment,
          branch: const RequestHistoryBranchSummary(
              id: 'test-almaty',
              name: 'Демо-парк',
              shortLabel: 'Локальный филиал'),
          package: package == null
              ? null
              : RequestHistoryPackageSummary(
                  id: package.id, name: package.name),
        ));
    return Success(BirthdayRequestSubmission(
        requestId: id,
        submittedAt: now,
        nextStep: 'Заявка сохранена только в памяти просмотра.'));
  }

  @override
  Future<Result<ContactRequestSubmission>> submitContactRequest(
      ContactRequestPayload payload) async {
    final id = 'local-${items.length + 1}';
    items.insert(
        0,
        RequestHistoryItem(
            id: id,
            type: RequestType.contact,
            status: RequestStatus.newRequest,
            createdAt: DateTime.now(),
            notes: payload.message));
    return Success(ContactRequestSubmission(
        requestId: id,
        type: RequestType.contact,
        status: RequestStatus.newRequest));
  }

  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async =>
      RequestHistoryFetchSuccess(items: List.of(items), total: items.length);
}
