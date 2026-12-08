import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/stage_device_login_repository.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';

MobileAuthSession _session(String token) => MobileAuthSession(
      user: null,
      phone: '+70000000001',
      accessToken: 'acc-$token',
      refreshToken: token,
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    );

class _AuthRepo extends Fake implements MobileAuthRepository {
  int emailLogins = 0;
  int clears = 0;

  @override
  Future<Result<MobileAuthSession>> loginWithEmail({
    required String email,
    required String password,
  }) async {
    emailLogins++;
    return Success(_session('email'));
  }

  @override
  Future<void> clearSession() async => clears++;
}

class _StageRepo implements StageDeviceLoginRepository {
  _StageRepo(this.result);
  Result<MobileAuthSession> result;
  int logins = 0;

  @override
  Future<Result<MobileAuthSession>> loginWithStageDevice() async {
    logins++;
    return result;
  }

  @override
  Future<Result<String>> stageDevicePublicKey({bool create = false}) async =>
      const Success('BAAA');
}

void main() {
  group('AppEnvironment.evaluateStageDeviceLoginAvailability', () {
    bool can({
      bool release = false,
      bool requested = true,
      bool closed = true,
      String env = 'staging',
      String url = AppEnvironment.closedIphoneApi,
      bool profileDev = true,
    }) =>
        AppEnvironment.evaluateStageDeviceLoginAvailability(
          releaseMode: release,
          requested: requested,
          closedIphoneRequested: closed,
          environment: env,
          apiBaseUrl: url,
          iphoneProfileDev: profileDev,
        );

    test('only iOS Profile-dev + closed staging + exact private https', () {
      expect(can(), isTrue);
    });

    test('refused for any other build, environment or host', () {
      expect(can(release: true), isFalse);
      expect(can(requested: false), isFalse);
      expect(can(closed: false), isFalse);
      expect(can(profileDev: false), isFalse);
      expect(can(env: 'production'), isFalse);
      expect(can(env: 'development'), isFalse);
      expect(can(url: 'https://api.boombala.kz/api/v1/mobile'), isFalse);
      expect(
        can(url: 'http://mobile-staging.boombala.kz:18443/api/v1/mobile'),
        isFalse,
      );
      expect(
        can(url: 'https://mobile-staging.boombala.kz/api/v1/mobile'),
        isFalse,
      );
      expect(can(url: '${AppEnvironment.closedIphoneApi}/'), isFalse);
      expect(can(url: ' ${AppEnvironment.closedIphoneApi}'), isFalse);
    });

    test('test binary (not Profile-dev) never enables it', () {
      expect(AppEnvironment.isStageDeviceLoginAvailable, isFalse);
    });
  });

  group('MobileAuthController.loginWithStageDevice', () {
    test('no repository or closed gate: never calls anything', () async {
      final stage = _StageRepo(Success(_session('t')));
      for (final controller in [
        MobileAuthController(repository: _AuthRepo()),
        MobileAuthController(
          repository: _AuthRepo(),
          stageDeviceLogin: stage,
        ),
        MobileAuthController(
          repository: _AuthRepo(),
          stageDeviceLoginAllowed: () => true,
        ),
      ]) {
        expect(controller.canStageDeviceLogin, isFalse);
        await controller.loginWithStageDevice();
        expect(controller.isAuthenticated, isFalse);
        expect(controller.status, MobileAuthStatus.error);
        final key = await controller.stageDevicePublicKey(create: true);
        expect(key, isA<Failure<String>>());
      }
      expect(stage.logins, 0);
    });

    test('one tap authenticates with the normal session', () async {
      final stage = _StageRepo(Success(_session('tester')));
      final controller = MobileAuthController(
        repository: _AuthRepo(),
        stageDeviceLogin: stage,
        stageDeviceLoginAllowed: () => true,
      );
      await controller.loginWithStageDevice();
      expect(stage.logins, 1);
      expect(controller.isAuthenticated, isTrue);
      expect(controller.session?.refreshToken, 'tester');
      expect(controller.status, MobileAuthStatus.authenticated);
      expect(controller.stageDeviceLoginError, isNull);
    });

    test('typed failure keeps the user signed out and never clears storage',
        () async {
      for (final error in StageDeviceLoginError.values) {
        final auth = _AuthRepo();
        final controller = MobileAuthController(
          repository: auth,
          stageDeviceLogin: _StageRepo(StageDeviceLoginFailure(error, '$error')),
          stageDeviceLoginAllowed: () => true,
        );
        await controller.loginWithStageDevice();
        expect(controller.isAuthenticated, isFalse);
        expect(controller.stageDeviceLoginError, error);
        expect(controller.errorMessage, '$error');
        expect(auth.clears, 0);
      }
    });

    test('an existing session is never replaced or cleared', () async {
      final auth = _AuthRepo();
      final stage = _StageRepo(
        const StageDeviceLoginFailure(StageDeviceLoginError.network, 'vpn'),
      );
      final controller = MobileAuthController(
        repository: auth,
        stageDeviceLogin: stage,
        stageDeviceLoginAllowed: () => true,
      );
      await controller.loginWithEmail(email: 'a@b.kz', password: 'x');
      expect(controller.session?.refreshToken, 'email');

      await controller.loginWithStageDevice();
      expect(stage.logins, 0);
      expect(controller.session?.refreshToken, 'email');
      expect(controller.isAuthenticated, isTrue);
      expect(auth.clears, 0);
    });

    test('a failed tester attempt does not break normal email login',
        () async {
      final auth = _AuthRepo();
      final controller = MobileAuthController(
        repository: auth,
        stageDeviceLogin: _StageRepo(
          const StageDeviceLoginFailure(StageDeviceLoginError.keyAbsent, 'k'),
        ),
        stageDeviceLoginAllowed: () => true,
      );
      await controller.loginWithStageDevice();
      expect(controller.status, MobileAuthStatus.error);

      await controller.loginWithEmail(email: 'a@b.kz', password: 'x');
      expect(auth.emailLogins, 1);
      expect(controller.isAuthenticated, isTrue);
    });

    test('dev-login gate is independent of the device-key gate', () {
      final controller = MobileAuthController(
        repository: _AuthRepo(),
        stageDeviceLogin: _StageRepo(Success(_session('t'))),
        stageDeviceLoginAllowed: () => true,
      );
      expect(controller.canDevLogin, isFalse);
      expect(controller.canStageDeviceLogin, isTrue);
    });
  });
}
