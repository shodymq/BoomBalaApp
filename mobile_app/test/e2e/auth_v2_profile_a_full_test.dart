// Opt-in E2E of the whole Profile A client path against a LOCAL disposable
// backend (combined rehearsal head, test runtime). Never production, no real
// number, no real OTP/SMS. Needs the dev harness that installs the Profile A
// overrides and exposes /__e2e/outage and /__e2e/reset-limits (outside the repo).
//   flutter test test/e2e/auth_v2_profile_a_full_test.dart \
//     --dart-define=E2E_BASE_URL=http://127.0.0.1:8793/api/v1/mobile \
//     --dart-define=E2E_RUN=<2 digits, unique per backend lifetime>
// Without E2E_BASE_URL every test is skipped.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/account_deletion/data/api_account_deletion_repository.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/domain/recovery_handle.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/security/data/api_account_security_repository.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';

const _base = String.fromEnvironment('E2E_BASE_URL');
const _run = String.fromEnvironment('E2E_RUN', defaultValue: '10');
const _consent = 'v1-pending-legal';
const _pw1 = 'fixture blue lemon river sky';
const _pw2 = 'fixture distant purple canyon 45';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = _base.isEmpty ? 'E2E_BASE_URL not set' : null;
  late MobileAuthSessionStorage storage;
  late ApiClient api;
  late ApiPhonePasswordRepository repo;
  late ApiAccountSecurityRepository sec;
  late ApiMobileAuthRepository auth;
  late String phone;
  var n = 0;

  String root() => _base.replaceFirst(RegExp(r'/api/v1/mobile$'), '');

  Future<void> resetLimits() async {
    // The backend admits 20 password hashes per minute per client; every test
    // starts from a clean quota so the suite measures behaviour, not pacing.
    await http.post(Uri.parse('${root()}/__e2e/reset-limits'));
  }

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    await resetLimits();
    storage = MobileAuthSessionStorage();
    api = ApiClient(baseUrl: _base, httpClient: http.Client());
    repo = ApiPhonePasswordRepository(apiClient: api, sessionStorage: storage);
    sec = ApiAccountSecurityRepository(apiClient: api, sessionStorage: storage);
    auth = ApiMobileAuthRepository(apiClient: api, sessionStorage: storage);
    // Fictional KZ-allowlist numbers only: +7 701 000 RRNN.
    phone = '+7 701 000 $_run${(n++).toString().padLeft(2, '0')}';
  });

  tearDown(() async {
    await http.post(Uri.parse('${root()}/__e2e/outage?on=0'));
  });

  Future<int> post(String path, Map<String, Object?> body) async =>
      (await http.post(Uri.parse('$_base$path'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode(body)))
          .statusCode;
  Future<int> me(String access) async =>
      (await http.get(Uri.parse('$_base/auth/me'),
              headers: {'authorization': 'Bearer $access'}))
          .statusCode;
  Future<int> refresh(String token) =>
      post('/auth/refresh', {'refresh_token': token});

  test('OTP OFF compatibility: no verification/recovery offered', skip: skip,
      () async {
    final c = await repo.config();
    expect(c.verificationEnabled, isFalse);
    expect(c.recoveryEnabled, isFalse);
    expect(c.otpTransports, isEmpty);
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    final caps = reg.session.authState!.capabilities;
    expect(caps.allows('verifyPhone', whenAbsent: true), isFalse);
    expect(caps.allows('changePhone', whenAbsent: true), isFalse);
    expect(caps.allows('passwordRecovery', whenAbsent: true), isFalse);
    // The Security Center capability reads hide every OTP entry point.
    final state = reg.session.authState;
    expect(state.canVerifyPhone, isFalse);
    expect(state.canChangePhone, isFalse);
    expect(state.canRotateRecoveryCodes, isFalse);
  });

  test('register, login, resume by key', skip: skip, () async {
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    final handle = RecoveryHandleFormat.normalizeInput(reg.recoveryHandle!);
    expect(RecoveryHandleFormat.isValid(handle), isTrue);
    final login = await repo.login(phone: phone, password: _pw1);
    expect(login.user!.id, reg.session.user!.id);
    final resumed = await repo.resume(recoveryHandle: handle, password: _pw1);
    expect(resumed.user!.id, reg.session.user!.id);
    // Neutral errors: wrong password / unknown phone look identical.
    for (final attempt in [
      () => repo.login(phone: phone, password: 'wrong wrong wrong'),
      () => repo.login(phone: '+7 701 000 99 99', password: _pw1),
    ]) {
      await expectLater(
          attempt(),
          throwsA(isA<PhonePasswordException>()
              .having((e) => e.code, 'code', 'invalid_credentials')
              .having((e) => e.statusCode, 'status', 401)));
    }
  });

  test('reauth: right and wrong password', skip: skip, () async {
    await repo.register(phone: phone, password: _pw1, consentVersion: _consent);
    final proof = await sec.reauthWithPassword(
        password: _pw1, purpose: ReauthPurpose.passwordChange);
    expect(proof.expiresAt.isAfter(DateTime.now()), isTrue);
    await expectLater(
        sec.reauthWithPassword(
            password: 'wrong wrong wrong', purpose: ReauthPurpose.handleRotate),
        throwsA(isA<AccountSecurityException>()
            .having((e) => e.code, 'code', 'invalid_credentials')));
  });

  test(
      'password change: old password refused, new session, old session revoked',
      skip: skip, () async {
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    final oldAccess = reg.session.accessToken;
    final oldRefresh = reg.session.refreshToken;
    final proof = await sec.reauthWithPassword(
        password: _pw1, purpose: ReauthPurpose.passwordChange);
    final result = await sec.changePassword(proof: proof, newPassword: _pw2);
    final fresh = result.session!;
    expect(fresh.user!.id, reg.session.user!.id);
    expect(fresh.refreshToken == oldRefresh, isFalse);
    // The replacement is already the durable session.
    expect((await storage.readSession())!.accessToken, fresh.accessToken);
    expect(await me(oldAccess), 401, reason: 'old session must be revoked');
    expect(await refresh(oldRefresh), 401);
    expect(await me(fresh.accessToken), 200);
    await expectLater(
        repo.login(phone: phone, password: _pw1),
        throwsA(isA<PhonePasswordException>()
            .having((e) => e.code, 'code', 'invalid_credentials')));
    expect((await repo.login(phone: phone, password: _pw2)).user!.id,
        reg.session.user!.id);
  });

  test('key rotation: old key refused, new key works', skip: skip, () async {
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    final oldKey = RecoveryHandleFormat.normalizeInput(reg.recoveryHandle!);
    final proof = await sec.reauthWithPassword(
        password: _pw1, purpose: ReauthPurpose.handleRotate);
    final String fresh;
    try {
      fresh = await repo.rotateRecoveryHandle(
          reauthProof:
              proof.consume(ReauthPurpose.handleRotate, DateTime.now()));
    } on PhonePasswordException catch (e) {
      // The accepted backend binding does not wire handle rotation yet
      // (get_handle_rotation_checkpoint raises feature_unavailable). That is a
      // backend capability gap, not a client defect: skip, do not fake it.
      if (e.code == 'feature_unavailable') {
        markTestSkipped('server does not expose recovery-key rotation');
        return;
      }
      rethrow;
    }
    final newKey = RecoveryHandleFormat.normalizeInput(fresh);
    expect(newKey == oldKey, isFalse);
    await expectLater(
        repo.resume(recoveryHandle: oldKey, password: _pw1),
        throwsA(isA<PhonePasswordException>()
            .having((e) => e.code, 'code', 'invalid_credentials')));
    expect((await repo.resume(recoveryHandle: newKey, password: _pw1)).user!.id,
        reg.session.user!.id);
  });

  test('revoke-others: other session ends, current stays', skip: skip,
      () async {
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    // A second device signs in with its own storage/client.
    final second = ApiPhonePasswordRepository(
        apiClient: ApiClient(baseUrl: _base, httpClient: http.Client()),
        sessionStorage: MobileAuthSessionStorage());
    final other = await second.login(phone: phone, password: _pw1);
    expect(await me(other.accessToken), 200);
    expect((await sec.listSessions()).length, 2);
    final proof = await sec.reauthWithPassword(
        password: _pw1, purpose: ReauthPurpose.sessionRevoke);
    expect(await sec.revokeOtherSessions(proof: proof), 1);
    expect(await me(other.accessToken), 401);
    expect(await me(reg.session.accessToken), 200);
    final left = await sec.listSessions();
    expect(left.length, 1);
    expect(left.single.isCurrent, isTrue);
  });

  test('password-only deletion: login and resume are impossible afterwards',
      skip: skip, () async {
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    final key = RecoveryHandleFormat.normalizeInput(reg.recoveryHandle!);
    final deletion = ApiAccountDeletionRepository(
        apiClient: api, sessionStorage: storage, onDeleted: () async {});
    final proof = await sec.reauthWithPassword(
        password: _pw1, purpose: ReauthPurpose.accountDeletion);
    final outcome = await deletion.deleteAccountWithPassword(proof);
    expect(outcome.scheduled, isFalse);
    expect(await me(reg.session.accessToken), 401);
    for (final attempt in [
      () => repo.login(phone: phone, password: _pw1),
      () => repo.resume(recoveryHandle: key, password: _pw1),
    ]) {
      await expectLater(
          attempt(),
          throwsA(isA<PhonePasswordException>()
              .having((e) => e.code, 'code', 'invalid_credentials')));
    }
  });

  test('429: canonical retryAfterSeconds, never an unlimited retry loop',
      skip: skip, () async {
    await repo.register(phone: phone, password: _pw1, consentVersion: _consent);
    PhonePasswordException? limited;
    var attempts = 0;
    for (; attempts < 12 && limited == null; attempts++) {
      try {
        await repo.login(phone: phone, password: 'wrong wrong wrong');
      } on PhonePasswordException catch (e) {
        if (e.code == 'rate_limited') limited = e;
      }
    }
    expect(limited, isNotNull);
    expect(limited!.statusCode, 429);
    expect(limited.retryAfterSeconds, inInclusiveRange(1, 3600));
    // The session of the very same account is untouched by the throttle.
    expect(await storage.readSession(), isNotNull);
  });

  test('503 on the authority: tokens are kept, nothing is discarded',
      skip: skip, () async {
    final reg = await repo.register(
        phone: phone, password: _pw1, consentVersion: _consent);
    final before = (await storage.readSession())!;
    await http.post(Uri.parse('${root()}/__e2e/outage?on=1'));

    final raw = await http.get(Uri.parse('$_base/auth/me'),
        headers: {'authorization': 'Bearer ${reg.session.accessToken}'});
    expect(raw.statusCode, 503);
    expect(int.parse(raw.headers['retry-after']!), greaterThan(0));
    final err = (jsonDecode(raw.body) as Map)['error'] as Map;
    expect(err['retryAfterSeconds'], int.parse(raw.headers['retry-after']!),
        reason: 'canonical JSON hint must equal the header');

    // Client: access check and refresh both fail softly.
    final synced = await auth.syncSession(before);
    expect(synced, isA<Failure>());
    final refreshed = await auth.refreshSession(before.refreshToken);
    expect(refreshed, isA<Failure>());
    final kept = await storage.readSession();
    expect(kept, isNotNull,
        reason: 'a temporary 503 must not log the user out');
    expect(kept!.accessToken, before.accessToken);
    expect(kept.refreshToken, before.refreshToken);

    // Login during the outage reports a retryable error, not credentials.
    await expectLater(
        repo.login(phone: phone, password: _pw1),
        throwsA(isA<PhonePasswordException>()
            .having((e) => e.statusCode, 'status', 503)
            .having((e) => e.code, 'code', isNot('invalid_credentials'))
            .having((e) => e.retryAfterSeconds, 'retry', greaterThan(0))));

    // Outage over: the very same tokens work again.
    await http.post(Uri.parse('${root()}/__e2e/outage?on=0'));
    expect(await me(before.accessToken), 200);
    expect(await refresh(before.refreshToken), 200);
  });
}
