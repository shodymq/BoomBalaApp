// Opt-in E2E of reauth / security / sessions against a LOCAL disposable backend
// (security-core branch, test runtime). Never production, no real numbers/OTP.
//   flutter test test/e2e/auth_v2_security_real_backend_test.dart \
//     --dart-define=E2E_BASE_URL=http://127.0.0.1:8792/api/v1/mobile \
//     --dart-define=E2E_RUN=<unique digits, 2 chars>
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/security/data/api_account_security_repository.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';

const _base = String.fromEnvironment('E2E_BASE_URL');
const _run = String.fromEnvironment('E2E_RUN', defaultValue: '70');
const _pw = 'blue lemon river sky';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = _base.isEmpty ? 'E2E_BASE_URL not set' : null;
  late MobileAuthSessionStorage storage;
  late ApiAccountSecurityRepository sec;
  late String phone;
  var n = int.tryParse(_run) ?? 70;

  setUp(() {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    storage = MobileAuthSessionStorage();
    sec = ApiAccountSecurityRepository(
        apiClient: ApiClient(baseUrl: _base, httpClient: http.Client()),
        sessionStorage: storage);
    phone = '+7 701 000 00 ${(n++).toString().padLeft(2, '0')}';
  });

  Future<void> registerSession() async {
    final repo = ApiPhonePasswordRepository(
        apiClient: ApiClient(baseUrl: _base, httpClient: http.Client()),
        sessionStorage: storage);
    await repo.register(
        phone: phone, password: _pw, consentVersion: 'v1-pending-legal');
  }

  Future<void> otherSession() async {
    final r = await http.post(Uri.parse('$_base/auth/phone/password/login'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode({'phone': phone, 'password': _pw}));
    expect(r.statusCode, 200);
  }

  test('reauth: ok / wrong password / purpose the server does not know',
      skip: skip, () async {
    await registerSession();
    final proof = await sec.reauthWithPassword(
        password: _pw, purpose: ReauthPurpose.passwordChange);
    expect(proof.purpose, ReauthPurpose.passwordChange);
    expect(proof.expiresAt.isAfter(DateTime.now()), isTrue);
    await expectLater(
        sec.reauthWithPassword(
            password: 'wrong wrong wrong', purpose: ReauthPurpose.handleRotate),
        throwsA(isA<AccountSecurityException>()
            .having((e) => e.code, 'code', 'invalid_credentials')));
    // phone_change is a purpose of the client contract the server does not
    // accept yet: 422 validation_error, never a proof.
    await expectLater(
        sec.reauthWithPassword(
            password: _pw, purpose: ReauthPurpose.phoneChange),
        throwsA(isA<AccountSecurityException>()
            .having((e) => e.code, 'code', 'validation_error')));
  });

  test('/me/security and /me/sessions parse (current marker, no tech ids)',
      skip: skip, () async {
    await registerSession();
    await otherSession();
    final snap = await sec.loadSecurity();
    expect(snap.hasPassword, isTrue);
    final list = await sec.listSessions();
    expect(list.length, 2);
    expect(list.where((s) => s.isCurrent).length, 1);
  });

  test('DELETE other / again / unknown / current', skip: skip, () async {
    await registerSession();
    await otherSession();
    final list = await sec.listSessions();
    final other = list.firstWhere((s) => !s.isCurrent);
    final current = list.firstWhere((s) => s.isCurrent);
    await sec.revokeSession(other.id);
    await sec.revokeSession(other.id); // repeat is 204
    await expectLater(
        sec.revokeSession('0' * 32),
        throwsA(isA<AccountSecurityException>()
            .having((e) => e.statusCode, 'status', 404)
            .having((e) => e.code, 'code', 'session_not_found')));
    expect((await sec.listSessions()).length, 1);
    await sec.revokeSession(current.id);
    await expectLater(
        sec.listSessions(), throwsA(isA<AccountSecurityException>()));
  });
}
