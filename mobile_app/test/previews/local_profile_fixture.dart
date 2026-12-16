import 'package:star_kids_mobile/core/storage/local_storage.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_settings_repository.dart';
import 'package:star_kids_mobile/features/notifications/domain/app_notification.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_history_repository.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_permission_status.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_update_payload.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';

class LocalProfileRepository implements ProfileRepository {
  UserProfile profile = const UserProfile(
    id: 'preview-user',
    firstName: 'Алима',
    lastName: 'Тест',
    phone: '+77000000000',
    onboardingCompleted: true,
  );

  @override
  Future<Result<UserProfile>> fetchProfile() async => Success(profile);

  @override
  Future<Result<UserProfile>> updateProfile(
      ProfileUpdatePayload payload) async {
    profile = profile.copyWith(
        firstName: payload.firstName, lastName: payload.lastName);
    return Success(profile);
  }

  @override
  Future<Result<UserProfile>> uploadAvatar({
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) async =>
      const Failure('Изменение фото недоступно в локальном просмотре.');

  @override
  Future<Result<void>> deleteAvatar() async =>
      const Failure('Удаление фото недоступно в локальном просмотре.');
}

class LocalChildrenRepository implements ChildrenRepository {
  LocalChildrenRepository({List<Child> initial = const []})
      : children = [...initial];

  final List<Child> children;
  String? lastConsent;
  int _nextId = 1;

  @override
  Future<Result<List<Child>>> fetchChildren() async =>
      Success(List.of(children));

  @override
  Future<Result<Child>> createChild({
    required String name,
    required DateTime birthDate,
    required ChildGender gender,
    String? childConsentVersion,
  }) async {
    lastConsent = childConsentVersion;
    final child = Child(
        id: 'local-${_nextId++}',
        name: name,
        birthDate: birthDate,
        gender: gender);
    children.add(child);
    return Success(child);
  }

  @override
  Future<Result<Child>> updateChild({
    required String childId,
    String? name,
    DateTime? birthDate,
    ChildGender? gender,
  }) async {
    final index = children.indexWhere((child) => child.id == childId);
    if (index < 0) return const Failure('Ребёнок не найден.');
    final old = children[index];
    final child = Child(
        id: old.id,
        name: name ?? old.name,
        birthDate: birthDate ?? old.birthDate,
        gender: gender ?? old.gender);
    children[index] = child;
    return Success(child);
  }

  @override
  Future<Result<void>> deleteChild(String childId) async {
    children.removeWhere((child) => child.id == childId);
    return const Success(null);
  }
}

class LocalRequestHistoryRepository implements RequestHistoryRepository {
  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async =>
      const RequestHistoryFetchSuccess(items: [], total: 0);
}

class LocalNotificationSettingsRepository
    implements NotificationSettingsRepository {
  @override
  Future<NotificationPermissionStatus> loadPermissionStatus() async =>
      NotificationPermissionStatus.unavailable;

  @override
  Future<NotificationPermissionStatus> requestPermission() async =>
      NotificationPermissionStatus.unavailable;

  @override
  Future<bool> openSystemSettings() async => false;
}

class LocalPreviewStorage extends LocalStorage {
  String? locale;
  String? themeMode;

  @override
  Future<void> saveLocale(String languageCode) async => locale = languageCode;

  @override
  Future<String?> readLocale() async => locale;

  @override
  Future<void> saveThemeMode(String mode) async => themeMode = mode;

  @override
  Future<String?> readThemeMode() async => themeMode;
}

class LocalNotificationHistoryRepository
    implements NotificationHistoryRepository {
  @override
  Future<List<AppNotification>> listNotifications(
          {required int limit, required int offset}) async =>
      const [];
}
