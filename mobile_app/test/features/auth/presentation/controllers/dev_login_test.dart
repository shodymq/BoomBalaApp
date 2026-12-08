import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/domain/dev_login_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/widgets/dev_login_sheet.dart';

MobileAuthSession _session() => MobileAuthSession(
  user: null,
  phone: '+77000000001',
  accessToken: 'a',
  refreshToken: 'r',
  tokenType: 'bearer',
  verifiedAt: DateTime(2026, 1, 1),
);

class _DevRepo extends Fake
    implements MobileAuthRepository, DevLoginRepository {
  _DevRepo(this.result);
  final Result<MobileAuthSession> result;
  int calls = 0;
  String? lastCredential;

  @override
  Future<Result<MobileAuthSession>> devLogin({
    required String phone,
    required String verificationId,
    required String credential,
  }) async {
    calls++;
    lastCredential = credential;
    return result;
  }

  int testerCalls = 0;

  @override
  Future<Result<MobileAuthSession>> testerLogin() async {
    testerCalls++;
    return result;
  }
}

class _PlainRepo extends Fake implements MobileAuthRepository {}

void main() {
  group('AppEnvironment.evaluateDevLoginAvailability', () {
    bool ok({
      bool release = false,
      bool requested = true,
      String env = 'development',
      String url = 'http://localhost:8000/api/v1/mobile',
    }) => AppEnvironment.evaluateDevLoginAvailability(
      releaseMode: release,
      requested: requested,
      environment: env,
      apiBaseUrl: url,
    );

    test('available only for explicit debug + development + loopback http', () {
      expect(ok(), isTrue);
      expect(ok(url: 'http://127.0.0.1:8100/api/v1/mobile'), isTrue);
      expect(ok(url: 'http://10.0.2.2:8000/api/v1/mobile'), isTrue);
    });

    test('refused in release, without the flag, outside development', () {
      expect(ok(release: true), isFalse);
      expect(ok(requested: false), isFalse);
      expect(ok(env: 'production'), isFalse);
      expect(ok(env: 'staging'), isFalse); // staging needs https
    });

    test('staging dev login is pinned to iOS Profile-dev and private URL', () {
      const staging = AppEnvironment.closedIphoneApi;
      bool can({
        String url = staging,
        bool release = false,
        bool allowed = true,
        bool device = true,
        String environment = 'staging',
      }) => AppEnvironment.evaluateDevLoginAvailability(
        releaseMode: release,
        requested: true,
        environment: environment,
        apiBaseUrl: url,
        closedIphoneRequested: allowed,
        iphoneProfileDev: device,
      );
      expect(can(), isTrue);
      expect(can(release: true), isFalse);
      expect(can(allowed: false), isFalse);
      expect(can(device: false), isFalse);
      expect(can(environment: 'production'), isFalse);
      expect(can(url: 'https://api.boombala.kz/api/v1/mobile'), isFalse);
      expect(
        can(url: 'https://mobile-staging.boombala.kz/api/v1/mobile'),
        isFalse,
      );
      expect(can(url: '$staging?redirect=1'), isFalse);
    });

    test('refused for non-loopback or https hosts (production API)', () {
      expect(ok(url: 'https://api.boombala.kz/api/v1/mobile'), isFalse);
      expect(ok(url: 'http://192.168.1.10:8000/api/v1/mobile'), isFalse);
      expect(ok(url: 'http://example.com/api/v1/mobile'), isFalse);
      expect(ok(url: 'not a url'), isFalse);
    });
  });

  test(
    'social auth config is waived only for non-release staging dev login',
    () {
      bool req(String env, {bool release = false, bool dev = true}) =>
          AppEnvironment.requiresSocialAuthConfiguration(
            environment: env,
            releaseMode: release,
            devLoginAvailable: dev,
          );
      expect(req('staging'), isFalse);
      expect(req('staging', dev: false), isTrue);
      expect(req('staging', release: true), isTrue);
      expect(req('production'), isTrue);
      expect(req('production', release: false, dev: true), isTrue);
    },
  );

  group('parseDevLoginOutput', () {
    test('reads the CLI output in any order', () {
      final parsed = parseDevLoginOutput(
        'credential=abc_DEF-1\nexpires_in_seconds=300\nverification_id=dev_123\n',
      );
      expect(parsed?.verificationId, 'dev_123');
      expect(parsed?.credential, 'abc_DEF-1');
    });

    test('rejects incomplete input', () {
      expect(parseDevLoginOutput('verification_id=dev_1'), isNull);
      expect(parseDevLoginOutput(''), isNull);
    });
  });

  group('MobileAuthController.loginWithDevCredential', () {
    test('gate closed: refuses and never calls the repository', () async {
      final repo = _DevRepo(Success(_session()));
      final controller = MobileAuthController(repository: repo);
      expect(controller.canDevLogin, isFalse);
      await controller.loginWithDevCredential(
        phone: '+77000000001',
        verificationId: 'dev_1',
        credential: 'c',
      );
      expect(repo.calls, 0);
      expect(controller.isAuthenticated, isFalse);
      expect(controller.status, MobileAuthStatus.error);
    });

    test('repository without dev support: gate stays closed', () {
      final controller = MobileAuthController(
        repository: _PlainRepo(),
        devLoginAllowed: () => true,
      );
      expect(controller.canDevLogin, isFalse);
    });

    test('gate open: authenticates with the normal session', () async {
      final repo = _DevRepo(Success(_session()));
      final controller = MobileAuthController(
        repository: repo,
        devLoginAllowed: () => true,
      );
      await controller.loginWithDevCredential(
        phone: ' +77000000001 ',
        verificationId: ' dev_1 ',
        credential: ' secret ',
      );
      expect(repo.calls, 1);
      expect(repo.lastCredential, 'secret');
      expect(controller.isAuthenticated, isTrue);
      expect(controller.status, MobileAuthStatus.authenticated);
    });

    test('invalid or expired credential keeps the user signed out', () async {
      final repo = _DevRepo(const Failure<MobileAuthSession>('expired'));
      final controller = MobileAuthController(
        repository: repo,
        devLoginAllowed: () => true,
      );
      await controller.loginWithDevCredential(
        phone: '+77000000001',
        verificationId: 'dev_1',
        credential: 'c',
      );
      expect(controller.isAuthenticated, isFalse);
      expect(controller.errorMessage, 'expired');
    });
  });

  group('MobileAuthController.loginAsTester', () {
    test('gate closed: refuses and never calls the repository', () async {
      final repo = _DevRepo(Success(_session()));
      final controller = MobileAuthController(repository: repo);
      await controller.loginAsTester();
      expect(repo.testerCalls, 0);
      expect(controller.isAuthenticated, isFalse);
    });

    test('enrolled device: one tap gives the normal session', () async {
      final repo = _DevRepo(Success(_session()));
      final controller = MobileAuthController(
        repository: repo,
        devLoginAllowed: () => true,
      );
      await controller.loginAsTester();
      expect(repo.testerCalls, 1);
      expect(controller.isAuthenticated, isTrue);
      expect(controller.status, MobileAuthStatus.authenticated);
    });

    test('revoked or unenrolled device stays signed out with a reason', () async {
      final repo = _DevRepo(const Failure<MobileAuthSession>('revoked'));
      final controller = MobileAuthController(
        repository: repo,
        devLoginAllowed: () => true,
      );
      await controller.loginAsTester();
      expect(controller.isAuthenticated, isFalse);
      expect(controller.errorMessage, 'revoked');
    });
  });
}
