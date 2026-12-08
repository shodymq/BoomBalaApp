import 'dart:convert';
import 'dart:typed_data';

import '../../../core/api/api_client.dart';
import '../../../core/utils/result.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/stage_device_login_repository.dart';
import 'mobile_auth_api_models.dart';
import 'mobile_auth_session_storage.dart';
import 'stage_device_key_store.dart';

/// Wire format shared with backend/app/core/security/stage_device.py:
/// PREFIX | challenge id (16) | nonce (32) | user id (16) | sha256(pubkey) (32).
abstract final class StageDeviceChallengeFormat {
  static final prefix = Uint8List.fromList(utf8.encode(
    'boombala:private-iphone-staging:sign-in:v1\u0000'
    'mobile-staging.boombala.kz:18443\u0000',
  ));
  static const challengeIdBytes = 16;
  static const nonceBytes = 32;
  static const userIdBytes = 16;
  static const fingerprintBytes = 32;
  static int get length =>
      prefix.length +
      challengeIdBytes +
      nonceBytes +
      userIdBytes +
      fingerprintBytes;
  static final challengeIdPattern = RegExp(r'^sdev_[0-9a-f]{32}$');

  static String encode(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');

  /// Canonical unpadded base64url only (same rule as the backend).
  static Uint8List? decode(String value) {
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(value)) return null;
    try {
      final bytes = base64Url.decode(base64Url.normalize(value));
      return encode(bytes) == value ? bytes : null;
    } on FormatException {
      return null;
    }
  }

  static Uint8List challengeIdToBytes(String challengeId) {
    final hex = challengeId.substring('sdev_'.length);
    return Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
  }

  /// Structure check before anything is signed. The native side repeats it
  /// and additionally binds the fingerprint to its own key.
  static bool matches(Uint8List message, String challengeId) {
    if (!challengeIdPattern.hasMatch(challengeId)) return false;
    if (message.length != length) return false;
    final expected = [...prefix, ...challengeIdToBytes(challengeId)];
    for (var i = 0; i < expected.length; i++) {
      if (message[i] != expected[i]) return false;
    }
    return true;
  }
}

class ApiStageDeviceLoginRepository implements StageDeviceLoginRepository {
  ApiStageDeviceLoginRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
    required StageDeviceKeyStore keyStore,
  })  : _apiClient = apiClient,
        _sessionStorage = sessionStorage,
        _keyStore = keyStore;

  final ApiClient _apiClient;
  final MobileAuthSessionStorage _sessionStorage;
  final StageDeviceKeyStore _keyStore;

  static const keyAbsentMessage =
      'Ключ этого iPhone ещё не создан. Создайте его и передайте публичный '
      'ключ администратору стенда.';
  static const keyTemporaryMessage =
      'Ключ устройства временно недоступен. Разблокируйте iPhone и '
      'попробуйте снова.';
  static const keyUnsupportedMessage =
      'Вход тестировщика работает только в iOS-сборке Profile-dev на '
      'iPhone с Secure Enclave.';
  static const keyFailedMessage =
      'Не удалось использовать ключ устройства. Попробуйте снова.';
  static const networkMessage =
      'Нет связи со стендом. Проверьте VPN и интернет и попробуйте снова.';
  static const unavailableMessage =
      'Вход тестировщика недоступен: он выключен на стенде или запрос '
      'пришёл не через VPN тестировщика.';
  static const rejectedMessage =
      'Стенд не принял подпись этого iPhone. Проверьте, что публичный ключ '
      'зарегистрирован, и попробуйте снова.';
  static const rateLimitedMessage =
      'Слишком много попыток входа. Подождите минуту и попробуйте снова.';
  static const serverTemporaryMessage =
      'Стенд временно недоступен. Попробуйте снова немного позже.';
  static const invalidChallengeMessage =
      'Стенд вернул некорректный запрос подписи. Вход отменён.';
  static const storageMessage =
      'Не удалось безопасно сохранить сессию на устройстве. Попробуйте снова.';
  static const unexpectedMessage =
      'Не удалось войти как тестировщик. Попробуйте снова.';

  @override
  Future<Result<String>> stageDevicePublicKey({bool create = false}) async {
    try {
      final key = await _keyStore.publicKey() ??
          (create ? await _keyStore.createKey() : null);
      if (key == null) {
        return const StageDeviceLoginFailure<String>(
          StageDeviceLoginError.keyAbsent,
          keyAbsentMessage,
        );
      }
      return Success<String>(StageDeviceChallengeFormat.encode(key));
    } on StageDeviceKeyException catch (error) {
      return _keyFailure<String>(error);
    }
  }

  @override
  Future<Result<MobileAuthSession>> loginWithStageDevice() async {
    try {
      // 1. Local key first: no network request without a usable key.
      final key = await _keyStore.publicKey();
      if (key == null) {
        return const StageDeviceLoginFailure<MobileAuthSession>(
          StageDeviceLoginError.keyAbsent,
          keyAbsentMessage,
        );
      }

      // 2. Challenge.
      final challenge = await _post('/auth/staging-device/challenge', {});
      if (!challenge.isSuccess) {
        return _httpFailure<MobileAuthSession>(challenge.statusCode);
      }
      final body = challenge.jsonBody;
      final challengeId = body?['challenge_id'];
      final encoded = body?['message'];
      if (challengeId is! String || encoded is! String) {
        return _invalidChallenge<MobileAuthSession>();
      }
      final message = StageDeviceChallengeFormat.decode(encoded);
      if (message == null ||
          !StageDeviceChallengeFormat.matches(message, challengeId)) {
        return _invalidChallenge<MobileAuthSession>();
      }

      // 3. Sign inside the Secure Enclave.
      final signature = await _keyStore.sign(
        challengeId: challengeId,
        message: message,
      );

      // 4. Exchange for the normal session.
      final exchange = await _post('/auth/staging-device/exchange', {
        'challenge_id': challengeId,
        'message': encoded,
        'signature': StageDeviceChallengeFormat.encode(signature),
      });
      if (!exchange.isSuccess) {
        return _httpFailure<MobileAuthSession>(exchange.statusCode);
      }
      final tokens = exchange.jsonBody;
      if (tokens == null) {
        return const StageDeviceLoginFailure<MobileAuthSession>(
          StageDeviceLoginError.unexpected,
          unexpectedMessage,
        );
      }
      final session =
          TokenResponseDto.fromJson(tokens).toDomain(verifiedAt: DateTime.now());
      await _sessionStorage.saveSession(session);
      return Success(session);
    } on StageDeviceKeyException catch (error) {
      return _keyFailure<MobileAuthSession>(error);
    } on _TransportException {
      return const StageDeviceLoginFailure<MobileAuthSession>(
        StageDeviceLoginError.network,
        networkMessage,
      );
    } on SessionPersistenceException {
      return const StageDeviceLoginFailure<MobileAuthSession>(
        StageDeviceLoginError.storage,
        storageMessage,
      );
    } catch (_) {
      return const StageDeviceLoginFailure<MobileAuthSession>(
        StageDeviceLoginError.unexpected,
        unexpectedMessage,
      );
    }
  }

  /// Any throw below the HTTP response (DNS, TLS, socket, timeout: VPN down)
  /// is a transport failure. It never touches stored sessions.
  Future<ApiClientResponse> _post(String path, Map<String, dynamic> body) async {
    try {
      return await _apiClient.postJson(path, body: body);
    } catch (_) {
      throw const _TransportException();
    }
  }

  static StageDeviceLoginFailure<T> _invalidChallenge<T>() =>
      StageDeviceLoginFailure<T>(
        StageDeviceLoginError.invalidChallenge,
        invalidChallengeMessage,
      );

  static StageDeviceLoginFailure<T> _httpFailure<T>(int status) {
    final (error, message) = switch (status) {
      401 => (StageDeviceLoginError.rejected, rejectedMessage),
      404 => (StageDeviceLoginError.unavailable, unavailableMessage),
      429 => (StageDeviceLoginError.rateLimited, rateLimitedMessage),
      422 => (StageDeviceLoginError.invalidChallenge, invalidChallengeMessage),
      >= 500 => (
          StageDeviceLoginError.serverTemporarilyUnavailable,
          serverTemporaryMessage,
        ),
      _ => (StageDeviceLoginError.unexpected, unexpectedMessage),
    };
    return StageDeviceLoginFailure<T>(error, message);
  }

  static StageDeviceLoginFailure<T> _keyFailure<T>(
    StageDeviceKeyException exception,
  ) {
    final (error, message) = switch (exception.kind) {
      StageDeviceKeyFailure.absent => (
          StageDeviceLoginError.keyAbsent,
          keyAbsentMessage,
        ),
      StageDeviceKeyFailure.temporarilyUnavailable => (
          StageDeviceLoginError.keyTemporarilyUnavailable,
          keyTemporaryMessage,
        ),
      StageDeviceKeyFailure.unsupported => (
          StageDeviceLoginError.keyUnsupported,
          keyUnsupportedMessage,
        ),
      StageDeviceKeyFailure.rejectedMessage => (
          StageDeviceLoginError.invalidChallenge,
          invalidChallengeMessage,
        ),
      StageDeviceKeyFailure.failed => (
          StageDeviceLoginError.keyFailed,
          keyFailedMessage,
        ),
    };
    return StageDeviceLoginFailure<T>(error, message);
  }
}

class _TransportException implements Exception {
  const _TransportException();
}
