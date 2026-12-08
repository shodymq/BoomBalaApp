import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/api_stage_device_login_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/data/stage_device_key_store.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/auth/domain/stage_device_login_repository.dart';

class _Mem implements FlutterSecureStorage {
  final data = <String, String>{};
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    if (i.memberName == #write) {
      data[a[#key] as String] = a[#value] as String;
      return Future<void>.value();
    }
    if (i.memberName == #read) {
      return Future<String?>.value(data[a[#key] as String]);
    }
    if (i.memberName == #delete) {
      data.remove(a[#key] as String);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

final _publicKey = Uint8List.fromList([4, ...List.filled(64, 7)]);
final _signature = Uint8List.fromList(List.filled(70, 9));

class _Keys implements StageDeviceKeyStore {
  Uint8List? key = _publicKey;
  StageDeviceKeyException? readError;
  StageDeviceKeyException? signError;
  int creates = 0;
  final signed = <({String id, Uint8List message})>[];

  @override
  Future<Uint8List?> publicKey() async {
    if (readError != null) throw readError!;
    return key;
  }

  @override
  Future<Uint8List> createKey() async {
    creates++;
    return key ??= _publicKey;
  }

  @override
  Future<Uint8List> sign({
    required String challengeId,
    required Uint8List message,
  }) async {
    if (signError != null) throw signError!;
    signed.add((id: challengeId, message: message));
    return _signature;
  }
}

const _challengeId = 'sdev_00112233445566778899aabbccddeeff';

String _message({String id = _challengeId, List<int>? prefix}) {
  final bytes = <int>[
    ...(prefix ?? StageDeviceChallengeFormat.prefix),
    ...StageDeviceChallengeFormat.challengeIdToBytes(id),
    ...List.filled(32, 1), // nonce
    ...List.filled(16, 2), // user id
    ...List.filled(32, 3), // fingerprint (checked natively)
  ];
  return StageDeviceChallengeFormat.encode(bytes);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

class _Net {
  final calls = <String>[];
  Map<String, dynamic>? exchangeBody;
  Object challenge = {
    'challenge_id': _challengeId,
    'message': _message(),
    'expires_in_seconds': 60,
  };
  int challengeStatus = 200;
  int exchangeStatus = 200;
  bool offline = false;

  Future<http.Response> handle(http.Request r) async {
    calls.add(r.url.path);
    if (offline) throw http.ClientException('VPN down');
    if (r.url.path.endsWith('/auth/staging-device/challenge')) {
      return _json(challenge, challengeStatus);
    }
    if (r.url.path.endsWith('/auth/staging-device/exchange')) {
      exchangeBody = jsonDecode(r.body) as Map<String, dynamic>;
      if (exchangeStatus != 200) return _json({}, exchangeStatus);
      return _json({
        'access_token': 'acc-tester',
        'refresh_token': 'ref-tester',
        'token_type': 'bearer',
        'expires_in_seconds': 1800,
        'refresh_expires_in_seconds': 86400,
        'user': {'id': 'tester', 'phone': '+70000000001'},
      });
    }
    return http.Response('', 404);
  }
}

MobileAuthSession _existing() => MobileAuthSession(
      user: const MobileAuthUser(id: 'A', phone: '+7'),
      phone: '+7',
      accessToken: 'acc-existing',
      refreshToken: 'ref-existing',
      tokenType: 'bearer',
      accessExpiresAt: DateTime.now().add(const Duration(minutes: 20)),
      verifiedAt: DateTime(2026, 1, 1),
    );

({
  ApiStageDeviceLoginRepository repo,
  MobileAuthSessionStorage storage,
  _Net net,
  _Keys keys,
}) _rig() {
  final storage = MobileAuthSessionStorage(
    secureStorage: _Mem(),
    allowMemoryFallback: false,
    platformTimeout: const Duration(milliseconds: 40),
    retryDelays: const [],
  );
  final net = _Net();
  final keys = _Keys();
  final repo = ApiStageDeviceLoginRepository(
    apiClient: ApiClient(
      baseUrl: 'https://mobile-staging.boombala.kz:18443/api/v1/mobile',
      httpClient: MockClient(net.handle),
    ),
    sessionStorage: storage,
    keyStore: keys,
  );
  return (repo: repo, storage: storage, net: net, keys: keys);
}

StageDeviceLoginError? _error(Result<Object?> r) =>
    r is StageDeviceLoginFailure ? r.error : null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('normal path', () {
    test('challenge -> enclave signature -> exchange -> stored session',
        () async {
      final r = _rig();
      final result = await r.repo.loginWithStageDevice();

      expect(result, isA<Success<MobileAuthSession>>());
      expect(r.net.calls, [
        '/api/v1/mobile/auth/staging-device/challenge',
        '/api/v1/mobile/auth/staging-device/exchange',
      ]);
      expect(r.keys.signed.single.id, _challengeId);
      expect(
        StageDeviceChallengeFormat.encode(r.keys.signed.single.message),
        _message(),
      );
      expect(r.net.exchangeBody, {
        'challenge_id': _challengeId,
        'message': _message(),
        'signature': StageDeviceChallengeFormat.encode(_signature),
      });
      // Existing storage: restore and refresh see the normal session.
      final stored = await r.storage.readSession();
      expect(stored?.refreshToken, 'ref-tester');
      expect(stored?.user?.id, 'tester');
    });

    test('public key is canonical unpadded base64url of the 65-byte point',
        () async {
      final r = _rig();
      final result = await r.repo.stageDevicePublicKey();
      final encoded = (result as Success<String>).data;
      expect(encoded.contains('='), isFalse);
      expect(StageDeviceChallengeFormat.decode(encoded), _publicKey);
      expect(r.net.calls, isEmpty, reason: 'registration is out of band');
    });

    test('create makes a key only when absent and never replaces one',
        () async {
      final r = _rig();
      await r.repo.stageDevicePublicKey(create: true);
      expect(r.keys.creates, 0);
      r.keys.key = null;
      final absent = await r.repo.stageDevicePublicKey();
      expect(_error(absent), StageDeviceLoginError.keyAbsent);
      expect(r.keys.creates, 0);
      final created = await r.repo.stageDevicePublicKey(create: true);
      expect(created, isA<Success<String>>());
      expect(r.keys.creates, 1);
    });
  });

  group('absent vs temporary key errors', () {
    test('absent key: no network request at all', () async {
      final r = _rig()..keys.key = null;
      final result = await r.repo.loginWithStageDevice();
      expect(_error(result), StageDeviceLoginError.keyAbsent);
      expect(r.net.calls, isEmpty);
    });

    test('locked Keychain is temporary, not absent', () async {
      final r = _rig()
        ..keys.readError = const StageDeviceKeyException(
          StageDeviceKeyFailure.temporarilyUnavailable,
        );
      final result = await r.repo.loginWithStageDevice();
      expect(_error(result), StageDeviceLoginError.keyTemporarilyUnavailable);
      expect(r.net.calls, isEmpty);
      final key = await r.repo.stageDevicePublicKey(create: true);
      expect(_error(key), StageDeviceLoginError.keyTemporarilyUnavailable);
      expect(r.keys.creates, 0, reason: 'never create over a locked keychain');
    });

    test('missing native channel is unsupported', () async {
      final r = _rig()
        ..keys.readError =
            const StageDeviceKeyException(StageDeviceKeyFailure.unsupported);
      final result = await r.repo.loginWithStageDevice();
      expect(_error(result), StageDeviceLoginError.keyUnsupported);
    });

    test('temporary failure while signing is reported as temporary',
        () async {
      final r = _rig()
        ..keys.signError = const StageDeviceKeyException(
          StageDeviceKeyFailure.temporarilyUnavailable,
        );
      final result = await r.repo.loginWithStageDevice();
      expect(_error(result), StageDeviceLoginError.keyTemporarilyUnavailable);
      expect(r.net.calls.length, 1, reason: 'no exchange without signature');
    });
  });

  group('API and VPN errors', () {
    test('VPN/network down is a network error', () async {
      final r = _rig()..net.offline = true;
      final result = await r.repo.loginWithStageDevice();
      expect(_error(result), StageDeviceLoginError.network);
      expect(r.keys.signed, isEmpty);
    });

    test('status codes map to distinct errors', () async {
      for (final (status, error) in [
        (404, StageDeviceLoginError.unavailable),
        (401, StageDeviceLoginError.rejected),
        (429, StageDeviceLoginError.rateLimited),
        (503, StageDeviceLoginError.serverTemporarilyUnavailable),
        (500, StageDeviceLoginError.serverTemporarilyUnavailable),
      ]) {
        final r = _rig()..net.challengeStatus = status;
        expect(_error(await r.repo.loginWithStageDevice()), error,
            reason: 'challenge $status');
        expect(r.keys.signed, isEmpty);
      }
    });

    test('exchange 401 (key not registered / expired) is rejected', () async {
      final r = _rig()..net.exchangeStatus = 401;
      final result = await r.repo.loginWithStageDevice();
      expect(_error(result), StageDeviceLoginError.rejected);
      expect(await r.storage.readSession(), isNull);
    });
  });

  group('challenge is validated before anything is signed', () {
    for (final (name, challenge) in [
      ('other purpose prefix', {
        'challenge_id': _challengeId,
        'message': _message(prefix: utf8.encode('other-purpose\u0000')),
      }),
      ('message for another challenge id', {
        'challenge_id': _challengeId,
        'message': _message(id: 'sdev_ffffffffffffffffffffffffffffffff'),
      }),
      ('malformed challenge id', {
        'challenge_id': 'dev_1',
        'message': _message(),
      }),
      ('padded base64', {
        'challenge_id': _challengeId,
        'message': '${_message()}=',
      }),
      ('missing fields', <String, Object>{}),
    ]) {
      test(name, () async {
        final r = _rig()..net.challenge = challenge;
        final result = await r.repo.loginWithStageDevice();
        expect(_error(result), StageDeviceLoginError.invalidChallenge);
        expect(r.keys.signed, isEmpty);
        expect(r.net.calls.length, 1);
      });
    }
  });

  group('a valid stored session survives every failure', () {
    Future<void> expectPreserved(
      void Function(_Net net, _Keys keys) breakIt,
    ) async {
      final r = _rig();
      await r.storage.saveSession(_existing());
      breakIt(r.net, r.keys);
      final result = await r.repo.loginWithStageDevice();
      expect(result, isA<Failure<MobileAuthSession>>());
      final stored = await r.storage.readSession();
      expect(stored?.refreshToken, 'ref-existing');
      expect(stored?.accessToken, 'acc-existing');
    }

    test('network failure', () => expectPreserved((n, _) => n.offline = true));
    test('server 503', () => expectPreserved((n, _) => n.challengeStatus = 503));
    test('exchange 401', () => expectPreserved((n, _) => n.exchangeStatus = 401));
    test(
      'locked keychain',
      () => expectPreserved(
        (_, k) => k.readError = const StageDeviceKeyException(
          StageDeviceKeyFailure.temporarilyUnavailable,
        ),
      ),
    );
  });

  group('MethodChannelStageDeviceKeyStore', () {
    const channel = MethodChannel('test/stage_device_key');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<StageDeviceKeyFailure?> kindFor(String code) async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: code),
      );
      try {
        await const MethodChannelStageDeviceKeyStore(channel: channel)
            .publicKey();
        return null;
      } on StageDeviceKeyException catch (e) {
        return e.kind;
      }
    }

    test('native error codes keep absent and temporary apart', () async {
      expect(await kindFor('absent'), StageDeviceKeyFailure.absent);
      expect(await kindFor('temporary'),
          StageDeviceKeyFailure.temporarilyUnavailable);
      expect(await kindFor('rejected_message'),
          StageDeviceKeyFailure.rejectedMessage);
      expect(await kindFor('whatever'), StageDeviceKeyFailure.failed);
    });

    test('null public key means absent; bytes pass through', () async {
      const store = MethodChannelStageDeviceKeyStore(channel: channel);
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      expect(await store.publicKey(), isNull);
      messenger.setMockMethodCallHandler(channel, (_) async => _publicKey);
      expect(await store.publicKey(), _publicKey);
    });

    test('no native handler (non Profile-dev build) is unsupported', () async {
      const store = MethodChannelStageDeviceKeyStore(
        channel: MethodChannel('test/unregistered'),
      );
      await expectLater(
        store.publicKey(),
        throwsA(isA<StageDeviceKeyException>().having(
          (e) => e.kind,
          'kind',
          StageDeviceKeyFailure.unsupported,
        )),
      );
    });
  });
}
