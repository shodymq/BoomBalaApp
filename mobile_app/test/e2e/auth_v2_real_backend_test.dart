// Opt-in end-to-end check of the real Flutter repositories against a LOCAL,
// disposable backend (never production, never a real number or real OTP):
//   flutter test test/e2e/auth_v2_real_backend_test.dart \
//     --dart-define=E2E_BASE_URL=http://127.0.0.1:8791/api/v1/mobile \
//     --dart-define=E2E_RUN=<unique 2 digits per backend lifetime>
// Without E2E_BASE_URL every test is skipped.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/domain/recovery_handle.dart';

const _base = String.fromEnvironment('E2E_BASE_URL');
const _run = String.fromEnvironment('E2E_RUN', defaultValue: '30');
const _consent = 'v1-e2e';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = _base.isEmpty ? 'E2E_BASE_URL not set' : null;

  late ApiPhonePasswordRepository repo;
  late MobileAuthSessionStorage storage;

  setUp(() {
    HttpOverrides.global = null; // allow real sockets to the local backend
    SharedPreferences.setMockInitialValues({});
    storage = MobileAuthSessionStorage();
    repo = ApiPhonePasswordRepository(
      apiClient: ApiClient(baseUrl: _base, httpClient: http.Client()),
      sessionStorage: storage,
    );
  });

  // Fictional KZ-allowlist numbers (701 prefix; 703 is rejected by the server).
  String phone(int n) =>
      '+7 701 0${_run.padLeft(2, '0')} 00 ${n.toString().padLeft(2, '0')}';

  test('config: dormant phoneV2 block parses', skip: skip, () async {
    final c = await repo.config();
    expect(c.present, isTrue);
    expect(c.passwordPolicy.minLength, 12);
    expect(c.passwordPolicy.maxLength, 128);
  });

  test('register -> handle, login, resume, neutral errors', skip: skip,
      () async {
    const pw = 'blue lemon river sky';
    final reg = await repo.register(
        phone: phone(11), password: pw, consentVersion: _consent);
    expect(reg.session.accessToken, isNotEmpty);
    expect(reg.session.authState?.phoneStatus, PhoneStatus.unverified);
    final handle = reg.recoveryHandle!;
    expect(
        RecoveryHandleFormat.isValid(
            RecoveryHandleFormat.normalizeInput(handle)),
        isTrue,
        reason: 'the real server key must pass the client key validator');
    expect(
        (await storage.readSession())!.refreshToken, reg.session.refreshToken);

    final login = await repo.login(phone: phone(11), password: pw);
    expect(login.user!.id, reg.session.user!.id);
    final resume = await repo.resume(
        recoveryHandle: RecoveryHandleFormat.normalizeInput(handle),
        password: pw);
    expect(resume.user!.id, reg.session.user!.id);

    await expectLater(
        repo.login(phone: phone(11), password: 'wrong wrong wrong'),
        throwsA(isA<PhonePasswordException>()
            .having((e) => e.code, 'code', 'invalid_credentials')));
    await expectLater(
        repo.login(phone: phone(12), password: pw),
        throwsA(isA<PhonePasswordException>()
            .having((e) => e.code, 'code', 'invalid_credentials')));
    await expectLater(
        repo.register(phone: phone(11), password: pw, consentVersion: _consent),
        throwsA(isA<PhonePasswordException>()
            .having((e) => e.code, 'code', 'credential_unavailable')));
  });

  test('syncSession (/auth/me + refresh) keeps authState and rotates tokens',
      skip: skip, () async {
    final reg = await repo.register(
        phone: phone(51),
        password: 'blue lemon river sky',
        consentVersion: _consent);
    final auth = ApiMobileAuthRepository(
        apiClient: ApiClient(baseUrl: _base, httpClient: http.Client()),
        sessionStorage: storage);
    final result = await auth.syncSession(reg.session);
    expect(result, isA<Success>());
    final synced = (result as Success).data;
    expect(synced, isNotNull);
    expect(synced.user!.id, reg.session.user!.id);
    expect(synced.authState?.phoneStatus, PhoneStatus.unverified);
    // The server must state the capability explicitly (true or false); a
    // missing key is the bug. The value itself depends on the backend binding
    // (changePassword is on in the Option A harness).
    final caps = synced.authState!.capabilities;
    expect(caps.allows('changePassword', whenAbsent: false),
        caps.allows('changePassword', whenAbsent: true),
        reason: 'changePassword capability must be explicit');
  });

  test('password length 11/12/128/129', skip: skip, () async {
    String p(int n) => ('xqzvbnmkjhgf' * 12).substring(0, n);
    Future<Object?> reg(int i, String pw) => repo
        .register(phone: phone(20 + i), password: pw, consentVersion: _consent)
        .then<Object?>((_) => 'ok')
        .catchError((Object e) => (e as PhonePasswordException).code);
    expect(await reg(1, p(11)), 'validation_error');
    expect(await reg(2, p(12)), 'ok');
    expect(await reg(3, p(128)), 'ok');
    expect(await reg(4, p(129)), 'validation_error');
  });

  test('rate limit carries a usable retry-after', skip: skip, () async {
    PhonePasswordException? limited;
    for (var i = 0; i < 12 && limited == null; i++) {
      try {
        await repo.login(phone: phone(41), password: 'wrong wrong wrong');
      } on PhonePasswordException catch (e) {
        if (e.code == 'rate_limited') limited = e;
      }
    }
    expect(limited, isNotNull);
    expect(limited!.retryAfterSeconds, greaterThan(0));
  });
}
