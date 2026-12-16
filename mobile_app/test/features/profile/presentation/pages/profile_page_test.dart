import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/settings/app_settings_controller.dart';
import 'package:star_kids_mobile/core/storage/local_storage.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/children/presentation/controllers/children_controller.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_permission_status.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_settings_repository.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/mobile_notifications_controller.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_update_payload.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/profile_page.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/request_history/presentation/controllers/request_history_controller.dart';
import 'package:star_kids_mobile/features/request_history/presentation/pages/request_history_page.dart';
import 'package:star_kids_mobile/features/requests/domain/request_status.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';

import '../../../../helpers/test_app_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ProfilePage', () {
    testWidgets(
        'settings opens the real request history with an active request',
        (tester) async {
      final item = RequestHistoryItem(
        id: 'request-1',
        type: RequestType.birthdayRequest,
        status: RequestStatus.inProgress,
        createdAt: DateTime(2026, 4, 9),
      );
      final requests = _FakeRequestHistoryRepository(items: [item], total: 1);
      final profile = ProfileController(
        profileRepository: _FakeProfileRepository(
          profile: const UserProfile(id: 'user-1', firstName: 'Алима'),
        ),
        requestHistoryRepository: requests,
      );
      final children = ChildrenController(
          repository: _FakeChildrenRepository(children: const []));
      final notifications = MobileNotificationsController(
        repository: const _FakeNotificationSettingsRepository(
          loadStatus: NotificationPermissionStatus.unknown,
        ),
      );
      final settings = AppSettingsController(localStorage: LocalStorage());
      final history = RequestHistoryController(repository: requests);
      addTearDown(() {
        profile.dispose();
        children.dispose();
        notifications.dispose();
        settings.dispose();
        history.dispose();
      });
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => SKTheme(
          dark: false,
          colors: SKColorScheme.light(),
          child: child!,
        ),
        home: HomePage(
          profileController: profile,
          childrenController: children,
        ),
        onGenerateRoute: (route) {
          if (route.name == AppRoutes.home) {
            return MaterialPageRoute<void>(
              builder: (_) => HomePage(
                profileController: profile,
                childrenController: children,
              ),
            );
          }
          if (route.name == AppRoutes.profile) {
            return MaterialPageRoute<void>(
              builder: (_) => ProfilePage(
                controller: profile,
                childrenControllerOverride: children,
                notificationsController: notifications,
                settingsControllerOverride: settings,
              ),
            );
          }
          expect(route.name, AppRoutes.myRequests);
          return MaterialPageRoute<void>(
            builder: (_) => RequestHistoryPage(controller: history),
          );
        },
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Профиль'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Мои заявки'));
      await tester.drag(find.byType(ListView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Мои заявки'));
      await tester.pumpAndSettle();
      expect(find.text('В работе'), findsOneWidget);
      expect(find.text('День рождения'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Главная'));
      await tester.pumpAndSettle();
      expect(find.text('Сравнить пакеты'), findsOneWidget);
    });

    testWidgets('success state opens personal data and settings',
        (tester) async {
      const profile = UserProfile(
        id: 'user-1',
        firstName: 'Алима',
        lastName: 'Тест',
        email: 'alima@example.com',
      );

      final previewItem = RequestHistoryItem(
        id: 'req-1',
        type: RequestType.contact,
        status: RequestStatus.newRequest,
        createdAt: DateTime.parse('2026-04-10T10:00:00Z'),
      );

      final controller = ProfileController(
        profileRepository: _FakeProfileRepository(profile: profile),
        requestHistoryRepository: _FakeRequestHistoryRepository(
          items: [previewItem],
          total: 1,
        ),
      );

      final notificationsController = MobileNotificationsController(
        repository: const _FakeNotificationSettingsRepository(
          loadStatus: NotificationPermissionStatus.unknown,
        ),
      );

      final childrenController = ChildrenController(
        repository: _FakeChildrenRepository(children: const []),
      );

      final settingsController = AppSettingsController(
        localStorage: LocalStorage(),
      );

      await tester.pumpWidget(
        buildTestApp(
          child: ProfilePage(
            controller: controller,
            notificationsController: notificationsController,
            childrenControllerOverride: childrenController,
            settingsControllerOverride: settingsController,
            appVersionOverride: '1.0.0',
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Мой аккаунт'), findsOneWidget);
      expect(find.text('Моя семья'), findsOneWidget);
      expect(find.text('Настройки'), findsOneWidget);
      await tester.tap(find.text('Редактировать'));
      await tester.pumpAndSettle();
      expect(find.text('Алима'), findsOneWidget);
      expect(find.text('Тест'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Назад'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      expect(find.text('Мои заявки'), findsOneWidget);
      // Push is off by default (MOBILE_FIREBASE_ENABLED=false): no toggle
      // that would ask for OS permission and then deliver nothing.
      expect(find.text('Push-уведомления'), findsNothing);
    });

    testWidgets('error state shows message and retry button', (tester) async {
      final controller = ProfileController(
        profileRepository: _FakeProfileRepository(
          failWith: 'Сервер недоступен.',
        ),
        requestHistoryRepository:
            _FakeRequestHistoryRepository(items: const [], total: 0),
      );

      final notificationsController = MobileNotificationsController(
        repository: const _FakeNotificationSettingsRepository(
          loadStatus: NotificationPermissionStatus.unknown,
        ),
      );

      final childrenController = ChildrenController(
        repository: _FakeChildrenRepository(children: const []),
      );

      final settingsController = AppSettingsController(
        localStorage: LocalStorage(),
      );

      await tester.pumpWidget(
        buildTestApp(
          child: ProfilePage(
            controller: controller,
            notificationsController: notificationsController,
            childrenControllerOverride: childrenController,
            settingsControllerOverride: settingsController,
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Не удалось загрузить профиль'), findsOneWidget);
      expect(find.text('Повторить'), findsOneWidget);
    });
  });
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
