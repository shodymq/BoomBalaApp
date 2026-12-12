import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_phone_password_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';

import '../../../helpers/auth_v2_fixtures.dart';

class _Call {
  _Call(this.method, this.path, this.body);
  final String method;
  final String path;
  final Map<String, dynamic>? body;
}

class _Harness {
  _Harness(this._respond, {String? label, String? platform}) {
    api = ApiClient(
      baseUrl: 'http://test.invalid/api/v1/mobile',
      httpClient: MockClient((request) async {
        calls.add(_Call(
          request.method,
          request.url.path,
          request.body.isEmpty
              ? null
              : jsonDecode(request.body) as Map<String, dynamic>,
        ));
        return _respond(request);
      }),
    );
    storage = MobileAuthSessionStorage();
    repo = ApiPhonePasswordRepository(
      apiClient: api,
      sessionStorage: storage,
      now: () => DateTime(2026, 5, 1),
      clientLabel: label,
      clientPlatform: platform,
    );
  }

  final Future<http.Response> Function(http.Request) _respond;
  final calls = <_Call>[];
  late final ApiClient api;
  late final MobileAuthSessionStorage storage;
  late final ApiPhonePasswordRepository repo;
}

http.Response _json(int status, Object body) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Future<PhonePasswordException> _caught(Future<Object?> Function() run) async {
  try {
    await run();
  } on PhonePasswordException catch (e) {
    return e;
  }
  fail('expected PhonePasswordException');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('success paths', () {
    test('register: camelCase body, 201 session + handle, saved to storage',
        () async {
      final h = _Harness(
          (_) async => _json(201, authV2Fixture('register_201_unverified')));
      final reg = await h.repo.register(
        phone: '+77011234567',
        password: 'correct horse battery',
        consentVersion: 'v1-test',
      );
      expect(h.calls.single.path, endsWith('/auth/phone/password/register'));
      expect(h.calls.single.body, {
        'phone': '+77011234567',
        'password': 'correct horse battery',
        'consentVersion': 'v1-test',
      });
      expect(reg.recoveryHandle, 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5');
      expect(reg.session.user!.id, 'fx-user-unverified');
      expect(reg.session.phone, isNull);
      expect(reg.session.authState!.phoneStatus, PhoneStatus.unverified);
      final stored = await h.storage.readSession();
      expect(stored!.user!.id, 'fx-user-unverified');
      expect(stored.authState!.phoneStatus, PhoneStatus.unverified);
    });

    test('register without a handle in the body yields null handle', () async {
      final h = _Harness(
          (_) async => _json(201, authV2Fixture('register_201_no_handle')));
      final reg = await h.repo.register(
          phone: '+77011234567', password: 'p' * 12, consentVersion: 'v');
      expect(reg.recoveryHandle, isNull);
    });

    test('login: body has only phone+password; authState verified', () async {
      final h = _Harness(
          (_) async => _json(200, authV2Fixture('login_200_verified')));
      final s = await h.repo.login(phone: '+77011234567', password: 'p' * 12);
      expect(h.calls.single.body!.keys.toSet(), {'phone', 'password'});
      expect(s.authState!.phoneStatus, PhoneStatus.verified);
      expect(s.authState!.capabilities.values['changePhone'], isTrue);
      expect(s.phone, '+77011234567');
    });

    test('login absent-state session has no phone/email', () async {
      final h =
          _Harness((_) async => _json(200, authV2Fixture('login_200_absent')));
      final s = await h.repo.login(phone: '+77011234567', password: 'x' * 12);
      expect(s.authState!.phoneStatus, PhoneStatus.absent);
      expect(s.phone, isNull);
    });

    test('resume: sends recoveryHandle+password to /resume', () async {
      final h =
          _Harness((_) async => _json(200, authV2Fixture('resume_200_absent')));
      final s = await h.repo.resume(recoveryHandle: 'ABCD', password: 'p' * 12);
      expect(h.calls.single.path, endsWith('/auth/phone/password/resume'));
      expect(h.calls.single.body, {
        'recoveryHandle': 'ABCD',
        'password': 'p' * 12,
      });
      expect(s.user!.id, 'fx-user-resumed');
    });

    test('a response without authState (older backend) still signs in',
        () async {
      final h = _Harness((_) async =>
          _json(200, authV2Fixture('login_200_legacy_no_authstate')));
      final s = await h.repo.login(phone: '+77011234567', password: 'x' * 12);
      expect(s.authState, isNull);
    });
  });

  group('V2 response shapes and headers', () {
    test('accepts {session: ...} as well as the flat body', () async {
      final h = _Harness(
          (_) async => _json(200, authV2Fixture('login_200_envelope_session')));
      final s = await h.repo.login(phone: '+77011234567', password: 'p' * 12);
      expect(s.user!.id, 'fx-user-verified');
      expect(s.authState!.phoneStatus, PhoneStatus.verified);
      expect((await h.storage.readSession())!.user!.id, 'fx-user-verified');
    });

    test('reauthenticationRequired is an explicit outcome, nothing stored',
        () async {
      final h = _Harness((_) async =>
          _json(200, authV2Fixture('completion_reauthentication_required')));
      final e =
          await _caught(() => h.repo.login(phone: '+7', password: 'p' * 12));
      expect(e.code, 'reauthentication_required');
      expect(await h.storage.readSession(), isNull);
    });

    test('create-session calls send platform/label headers', () async {
      final headers = <Map<String, String>>[];
      final h = _Harness((r) async {
        headers.add(r.headers);
        return _json(200, authV2Fixture('login_200_absent'));
      }, label: 'Pixel 7 <script>/x', platform: 'android');
      await h.repo.login(phone: '+7', password: 'p' * 12);
      await h.repo.resume(recoveryHandle: 'X', password: 'p' * 12);
      for (final hd in headers) {
        expect(hd['X-Client-Platform'], 'android');
        expect(hd['X-Client-Label'], 'Pixel 7 scriptx');
      }
    });

    test('label rules: <=40 chars, allowed set only, empty => omitted', () {
      expect(
          ApiPhonePasswordRepository.sanitizeClientLabel('a' * 60)!.length, 40);
      expect(ApiPhonePasswordRepository.sanitizeClientLabel('Моя 😀'), isNull);
      expect(
          ApiPhonePasswordRepository.sanitizeClientLabel('A-b_c 1'), 'A-b_c 1');
      expect(ApiPhonePasswordRepository.sanitizeClientLabel(null), isNull);
    });

    test('session_displaced has its own refresh code in the error map',
        () async {
      final h = _Harness((_) async =>
          _json(401, authV2Fixture('error_session_displaced_401')));
      final e = await _caught(() => h.repo.login(phone: '+7', password: 'x'));
      expect(e.code, 'session_displaced');
    });

    test('rotate interface: bearer + reauthProof, returns the new key',
        () async {
      Map<String, String>? seen;
      final h = _Harness((r) async {
        seen = r.headers;
        if (r.url.path.endsWith('/handle/rotate')) {
          return _json(200, {'recoveryHandle': 'NEWKEY'});
        }
        return _json(200, authV2Fixture('login_200_absent'));
      });
      await h.repo.login(phone: '+7', password: 'p' * 12);
      expect(
          await h.repo.rotateRecoveryHandle(reauthProof: 'proof-1'), 'NEWKEY');
      expect(h.calls.last.body, {'reauthProof': 'proof-1'});
      expect(seen!['Authorization'], startsWith('Bearer '));
    });
  });

  group('config', () {
    test('parses per-flow flags and policy', () async {
      final h =
          _Harness((_) async => _json(200, authV2Fixture('config_all_on')));
      final c = await h.repo.config();
      expect(h.calls.single.method, 'GET');
      expect(h.calls.single.path, endsWith('/auth/phone/config'));
      expect(
          c.loginEnabled && c.registrationEnabled && c.recoveryEnabled, isTrue);
      expect(c.verificationEnabled, isFalse);
      expect(c.present, isTrue);
      expect(c.otpTransports, ['sms']);
      expect(c.minClientVersion, '1.0.0');
      expect(c.passwordPolicy.minLength, 12);
      expect(c.passwordPolicy.maxLength, 128);
    });

    test('rollback shape: registration closed, login stays', () async {
      final h = _Harness(
          (_) async => _json(200, authV2Fixture('config_registration_closed')));
      final c = await h.repo.config();
      expect(c.registrationEnabled, isFalse);
      expect(c.loginEnabled, isTrue);
      expect(c.resumeEnabled, isTrue); // follows login
      expect(c.recoveryEnabled, isFalse);
    });

    test('a legacy config (no phoneV2 block) hides V2 entirely', () async {
      final h = _Harness(
          (_) async => _json(200, authV2Fixture('config_legacy_only')));
      final c = await h.repo.config();
      expect(c.loginEnabled, isFalse);
      expect(c.resumeEnabled, isFalse);
      expect(c.recoveryEnabled, isFalse);
      expect(c.present, isFalse);
      expect(c.anyFlowEnabled, isFalse);
      expect(c.passwordPolicy.minLength, 12);
      expect(c.passwordPolicy.maxLength, 128);
    });

    test('flags at the top level (outside phoneV2) are ignored', () {
      final c = PhoneV2Config.parse({'loginEnabled': true});
      expect(c.loginEnabled, isFalse);
      expect(c.present, isFalse);
    });

    test('policy values come from the server; the floor is 12', () {
      PasswordPolicy p(Object? raw) => PhoneV2Config.parse({
            'phoneV2': {'loginEnabled': true, 'passwordPolicy': raw},
          }).passwordPolicy;
      expect(p({'minLength': 8}).minLength, 12);
      expect(p({'minLength': 14, 'maxLength': 64}).minLength, 14);
      expect(p({'minLength': 14, 'maxLength': 64}).maxLength, 64);
      expect(p({'minLength': 20, 'maxLength': 10}).maxLength, 128);
      expect(p('junk').minLength, 12);
      expect(p(null).maxLength, 128);
      expect(PhoneV2Config.parse('junk').anyFlowEnabled, isFalse);
    });

    test('pausing registration does not hide login/resume', () {
      final c = PhoneV2Config.parse({
        'phoneV2': {'registrationEnabled': false, 'loginEnabled': true},
      });
      expect(c.anyFlowEnabled, isTrue);
      expect(c.resumeEnabled, isTrue);
    });
  });

  group('errors by error.code', () {
    final cases = <String, (int, String, String)>{
      'invalid_credentials': (
        401,
        'error_invalid_credentials_401',
        'invalid_credentials'
      ),
      'credential_unavailable': (
        409,
        'error_credential_unavailable_409',
        'credential_unavailable'
      ),
      'validation_error': (422, 'error_validation_422', 'validation_error'),
      'rate_limited': (429, 'error_rate_limited_429', 'rate_limited'),
      'unavailable': (
        503,
        'error_unavailable_503',
        'auth_temporarily_unavailable'
      ),
      'feature_unavailable (404)': (
        404,
        'error_feature_unavailable_404',
        'feature_unavailable'
      ),
    };
    for (final entry in cases.entries) {
      test(entry.key, () async {
        final (status, fixture, code) = entry.value;
        final h = _Harness((_) async => _json(status, authV2Fixture(fixture)));
        final e = await _caught(
            () => h.repo.login(phone: '+77011234567', password: 'p' * 12));
        expect(e.code, code);
        expect(e.statusCode, status);
        expect(await h.storage.readSession(), isNull,
            reason: 'a failed call must not store a session');
      });
    }

    test('retryAfterSeconds comes from the body for 429 and 503', () async {
      var h = _Harness(
          (_) async => _json(429, authV2Fixture('error_rate_limited_429')));
      expect(
          (await _caught(() => h.repo.login(phone: '+7', password: 'p')))
              .retryAfterSeconds,
          42);
      h = _Harness(
          (_) async => _json(503, authV2Fixture('error_unavailable_503')));
      expect(
          (await _caught(() => h.repo
                  .register(phone: '+7', password: 'p', consentVersion: 'v')))
              .retryAfterSeconds,
          30);
    });

    test('real backend 429 shape (details[retryAfterSeconds]) is understood',
        () async {
      final h = _Harness((_) async =>
          _json(429, authV2Fixture('error_rate_limited_real_429')));
      final e = await _caught(() => h.repo.login(phone: '+7', password: 'p'));
      expect(e.code, 'rate_limited');
      expect(e.retryAfterSeconds, 56);
    });

    test('a plain 404 without the code is NOT feature_unavailable', () async {
      final h = _Harness((_) async => _json(404, {'detail': 'Not Found'}));
      final e = await _caught(() => h.repo.login(phone: '+7', password: 'p'));
      expect(e.code, 'unknown');
    });

    test('bare 429/503 from a proxy map to rate_limited / unavailable',
        () async {
      var h = _Harness((_) async => http.Response('slow down', 429));
      expect(
          (await _caught(() => h.repo.login(phone: '+7', password: 'p'))).code,
          'rate_limited');
      h = _Harness((_) async => http.Response('<html>', 503));
      expect(
          (await _caught(() => h.repo.login(phone: '+7', password: 'p'))).code,
          'auth_temporarily_unavailable');
    });

    test('transport failure is network and is not retried', () async {
      final h = _Harness((_) async => throw http.ClientException('offline'));
      final e = await _caught(() => h.repo.login(phone: '+7', password: 'p'));
      expect(e.code, 'network');
      expect(h.calls, hasLength(1));
    });

    test('config transport failure is network', () async {
      final h = _Harness((_) async => throw http.ClientException('offline'));
      expect((await _caught(() => h.repo.config())).code, 'network');
    });

    test('a 200 without tokens is bad_response and stores nothing', () async {
      final h = _Harness((_) async => _json(200, {'ok': true}));
      final e = await _caught(() => h.repo.login(phone: '+7', password: 'p'));
      expect(e.code, 'bad_response');
      expect(await h.storage.readSession(), isNull);
    });

    test('a 200 without a user id is bad_response', () async {
      final body = authV2Fixture('login_200_absent')..['user'] = {'id': ''};
      final h = _Harness((_) async => _json(200, body));
      expect(
          (await _caught(() => h.repo.login(phone: '+7', password: 'p'))).code,
          'bad_response');
    });

    test('a 5xx is never retried automatically', () async {
      final h = _Harness((_) async => _json(500, {
            'error': {'code': 'x'}
          }));
      await _caught(() =>
          h.repo.register(phone: '+7', password: 'p', consentVersion: 'v'));
      expect(h.calls, hasLength(1));
    });
  });

  group('secrets', () {
    test('nothing is printed while handling success and failures', () async {
      const password = 'SuperSecretPassw0rd-never-log';
      const phone = '+77019998877';
      final printed = <String>[];
      final previous = debugPrint;
      debugPrint =
          (String? message, {int? wrapWidth}) => printed.add(message ?? '');
      try {
        final cases = <Future<Object?> Function()>[
          () => _Harness((_) async =>
                  _json(201, authV2Fixture('register_201_unverified')))
              .repo
              .register(phone: phone, password: password, consentVersion: 'v'),
          () => _Harness((_) async =>
                  _json(401, authV2Fixture('error_invalid_credentials_401')))
              .repo
              .login(phone: phone, password: password),
          () => _Harness((_) async => throw http.ClientException('x'))
              .repo
              .resume(recoveryHandle: 'HANDLE-SECRET', password: password),
        ];
        for (final run in cases) {
          try {
            await run();
          } on PhonePasswordException catch (e) {
            printed.add(e.toString());
          }
        }
      } finally {
        debugPrint = previous;
      }
      final all = printed.join('\n');
      for (final secret in [
        password,
        phone,
        'HANDLE-SECRET',
        'FX7K9M2P',
        'fx-access',
        'fx-refresh',
      ]) {
        expect(all.contains(secret), isFalse, reason: secret);
      }
    });

    test('exception text carries only the code', () {
      const e = PhonePasswordException('rate_limited', retryAfterSeconds: 5);
      expect(e.toString(), 'PhonePasswordException(rate_limited)');
    });
  });
}
