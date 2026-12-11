import '../../../core/api/api_client.dart';
import '../../../core/utils/result.dart';
import '../domain/auth_state.dart';
import '../domain/dev_login_repository.dart';
import '../domain/mobile_auth_repository.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/mobile_auth_user.dart';
import '../domain/otp_challenge.dart';
import 'mobile_auth_authorization.dart';
import 'mobile_auth_api_models.dart';
import 'mobile_auth_session_storage.dart';
import 'phone_auth_api.dart';
import '../domain/phone_auth.dart';

class ApiMobileAuthRepository
    implements MobileAuthRepository, DevLoginRepository, PhoneSignInRepository {
  ApiMobileAuthRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
  })  : _apiClient = apiClient,
        _sessionStorage = sessionStorage;

  final ApiClient _apiClient;
  final MobileAuthSessionStorage _sessionStorage;

  /// Called after [syncSession] proved the current refresh token revoked and
  /// cleared storage. Feature repositories (profile, children, onboarding,
  /// request history, customer QR) reach this path on a 401, so the UI must
  /// be told to leave the signed-in shell.
  void Function(MobileAuthSession revoked)? onSessionRevoked;

  /// Called (before [onSessionRevoked]) when the refresh was refused with the
  /// V2 `session_displaced` code, so the UI can say why.
  void Function(MobileAuthSession displaced)? onSessionDisplaced;

  @override
  Future<Result<MobileAuthSession>> registerWithEmail({
    required String email,
    required String password,
  }) {
    return _submitEmailAuth(
      path: '/auth/register',
      email: email,
      password: password,
      duplicateEmailMessage:
          'Эта электронная почта уже зарегистрирована. Войдите в аккаунт.',
      fallbackMessage:
          'Не удалось зарегистрироваться. Проверьте интернет и попробуйте снова.',
    );
  }

  @override
  Future<Result<MobileAuthSession>> loginWithEmail({
    required String email,
    required String password,
  }) {
    return _submitEmailAuth(
      path: '/auth/login',
      email: email,
      password: password,
      invalidCredentialsMessage: 'Проверьте почту и пароль.',
      fallbackMessage:
          'Не удалось войти. Проверьте интернет и попробуйте снова.',
    );
  }

  @override
  Future<Result<MobileAuthSession>> exchangeClerkSession({
    required String sessionToken,
  }) async {
    try {
      final response = await _apiClient.postJson(
        '/auth/clerk/exchange',
        body: {'session_token': sessionToken.trim()},
      );

      if (response.isSuccess) {
        final session = await _storeTokenResponse(response.jsonBody);
        if (session != null) {
          return Success<MobileAuthSession>(session);
        }

        return const Failure<MobileAuthSession>(
          'Не удалось завершить вход через социальный аккаунт. Попробуйте снова.',
        );
      }

      if (response.statusCode == 401) {
        return const Failure<MobileAuthSession>(
          'Не удалось подтвердить социальный вход. Попробуйте снова.',
        );
      }

      if (response.statusCode == 409) {
        return const Failure<MobileAuthSession>(
          'Этот аккаунт уже связан с другим профилем Boom Bala.',
        );
      }

      if (response.statusCode == 422) {
        return const Failure<MobileAuthSession>(
          'Подтвердите email во внешнем аккаунте и попробуйте снова.',
        );
      }

      return const Failure<MobileAuthSession>(
        'Не удалось войти через социальный аккаунт. Проверьте интернет и попробуйте снова.',
      );
    } on SessionPersistenceException {
      return const Failure<MobileAuthSession>(
        'Не удалось безопасно сохранить сессию на устройстве. Попробуйте снова.',
      );
    } catch (_) {
      return const Failure<MobileAuthSession>(
        'Не удалось войти через социальный аккаунт. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  @override
  Future<OtpChallenge> requestPhoneSignInCode({
    required String phone,
    required String locale,
  }) async {
    final response = await phonePost(
      _apiClient,
      '/otp/request',
      {'phone': phone, 'locale': locale},
    );
    if (!response.isSuccess) throw phoneFailure(response);
    return challengeFrom(response, phone: phone);
  }

  @override
  Future<Result<MobileAuthSession>> verifyPhoneSignIn({
    required String phone,
    required String verificationId,
    required String code,
  }) async {
    final response = await phonePost(
      _apiClient,
      '/otp/verify',
      {'phone': phone, 'verificationId': verificationId, 'code': code},
    );
    if (!response.isSuccess) throw phoneFailure(response);
    try {
      final session = await _storeTokenResponse(response.jsonBody);
      if (session != null) return Success<MobileAuthSession>(session);
    } on SessionPersistenceException {
      throw const PhoneAuthException('session_storage');
    }
    throw const PhoneAuthException('bad_response');
  }

  @override
  Future<Result<OtpChallenge>> requestOtp(String phone) async {
    try {
      final response = await _apiClient.postJson(
        '/auth/request-otp',
        body: {'phone': phone},
      );

      if (response.isSuccess && response.jsonBody != null) {
        final challenge = OtpRequestResponseDto.fromJson(
          response.jsonBody!,
        ).toDomain(
          phone: phone,
          requestedAt: DateTime.now(),
        );
        return Success<OtpChallenge>(challenge);
      }

      if (response.statusCode == 422) {
        return const Failure<OtpChallenge>(
          'Введите корректный номер телефона.',
        );
      }

      return const Failure<OtpChallenge>(
        'Не удалось отправить код. Проверьте интернет и попробуйте снова.',
      );
    } catch (_) {
      return const Failure<OtpChallenge>(
        'Не удалось отправить код. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  @override
  Future<Result<MobileAuthSession>> verifyOtp({
    required String phone,
    required String code,
    required String verificationId,
  }) async {
    try {
      final response = await _apiClient.postJson(
        '/auth/verify-otp',
        body: {
          'phone': phone,
          'code': code,
          'verification_id': verificationId,
        },
      );

      if (response.isSuccess) {
        final session = await _storeTokenResponse(response.jsonBody);
        if (session != null) {
          return Success<MobileAuthSession>(session);
        }

        return const Failure<MobileAuthSession>(
          'Не удалось подтвердить код. Попробуйте снова немного позже.',
        );
      }

      if (response.statusCode == 422 || response.statusCode == 401) {
        return const Failure<MobileAuthSession>(
          'Проверьте код и попробуйте еще раз.',
        );
      }

      return const Failure<MobileAuthSession>(
        'Не удалось подтвердить код. Попробуйте снова немного позже.',
      );
    } on SessionPersistenceException {
      return const Failure<MobileAuthSession>(
        'Не удалось безопасно сохранить сессию на устройстве. Попробуйте снова.',
      );
    } catch (_) {
      return const Failure<MobileAuthSession>(
        'Не удалось подтвердить код. Попробуйте снова немного позже.',
      );
    }
  }

  @override
  Future<Result<MobileAuthSession>> devLogin({
    required String phone,
    required String verificationId,
    required String credential,
  }) async {
    try {
      final response = await _apiClient.postJson(
        '/auth/dev-login',
        body: {
          'phone': phone,
          'verification_id': verificationId,
          'credential': credential,
        },
      );
      if (response.isSuccess) {
        final session = await _storeTokenResponse(response.jsonBody);
        if (session != null) {
          return Success<MobileAuthSession>(session);
        }
        return const Failure<MobileAuthSession>(
          'Dev-вход: сервер вернул неполную сессию.',
        );
      }
      if (response.statusCode == 401) {
        return const Failure<MobileAuthSession>(
          'Dev-вход: учётные данные недействительны или истекли.',
        );
      }
      if (response.statusCode == 404) {
        return const Failure<MobileAuthSession>(
          'Dev-вход недоступен на этом сервере.',
        );
      }
      return const Failure<MobileAuthSession>(
        'Dev-вход не выполнен. Проверьте локальный сервер.',
      );
    } on SessionPersistenceException {
      return const Failure<MobileAuthSession>(
        'Не удалось безопасно сохранить сессию на устройстве. Попробуйте снова.',
      );
    } catch (_) {
      return const Failure<MobileAuthSession>(
        'Dev-вход не выполнен. Проверьте локальный сервер.',
      );
    }
  }

  @override
  Future<MobileAuthSession?> restoreSession() {
    return _sessionStorage.readSession();
  }

  static const _persistFailureMessage =
      'Не удалось безопасно сохранить сессию на устройстве. Попробуйте снова.';
  static const _supersededMessage = 'Сессия изменилась. Повторите действие.';

  @override
  Future<Result<MobileAuthSession?>> syncSession(
    MobileAuthSession session,
  ) async {
    try {
      // Never trust the caller's object: a rotation may already have produced
      // a newer session that is not durable yet (or a logout/another account
      // may have replaced it). The storage is the single source of truth.
      final current = _sessionStorage.resolveCurrent(session);
      if (current == null) {
        return const Failure<MobileAuthSession?>(_supersededMessage);
      }
      session = current;
      final epoch = _sessionStorage.epoch;

      final currentUserResponse = await _getCurrentUserResponse(
        session.accessToken,
      );

      if (currentUserResponse.isSuccess) {
        final currentUser = _parseCurrentUser(currentUserResponse.jsonBody);
        if (currentUser != null) {
          final updatedSession = session.copyWith(
            user: currentUser,
            phone: currentUser.phone,
            email: currentUser.email,
            // /auth/me carries the fresh authState (Auth V2); when absent the
            // cached hint is kept (older backend).
            authState: AuthState.tryParse(
              currentUserResponse.jsonBody?['authState'],
            ),
          );
          await _sessionStorage.saveSession(
            updatedSession,
            expectedEpoch: epoch,
            retainOnFailure: true,
          );
          return Success<MobileAuthSession?>(updatedSession);
        }
      }

      if (currentUserResponse.statusCode == 401) {
        final outcome = await _refreshOnce(session.refreshToken, epoch);
        switch (outcome.kind) {
          case _RefreshKind.persisted:
            return Success<MobileAuthSession?>(outcome.session);
          case _RefreshKind.notPersisted:
            // Rotation succeeded but durable storage failed. The fresh session
            // is retained in memory by the storage; report it honestly.
            return const Failure<MobileAuthSession?>(_persistFailureMessage);
          case _RefreshKind.unauthorized:
          case _RefreshKind.displaced:
            // Only a refresh token that is STILL the current one may end the
            // session; a stale token's 401 must not destroy a newer session.
            final now = _sessionStorage.resolveCurrent(session);
            if (now == null ||
                now.refreshToken != session.refreshToken ||
                _sessionStorage.epoch != epoch) {
              return const Failure<MobileAuthSession?>(_supersededMessage);
            }
            await _sessionStorage.clearSession();
            if (outcome.kind == _RefreshKind.displaced) {
              onSessionDisplaced?.call(session);
            }
            onSessionRevoked?.call(session);
            return const Success<MobileAuthSession?>(null);
          case _RefreshKind.superseded:
            return const Failure<MobileAuthSession?>(_supersededMessage);
          case _RefreshKind.failed:
            return const Failure<MobileAuthSession?>(
              'Не удалось обновить профиль. Проверьте интернет и попробуйте снова.',
            );
        }
      }

      return const Failure<MobileAuthSession?>(
        'Не удалось обновить профиль. Попробуйте снова немного позже.',
      );
    } on SessionSupersededException {
      return const Failure<MobileAuthSession?>(_supersededMessage);
    } on SessionPersistenceException {
      return const Failure<MobileAuthSession?>(_persistFailureMessage);
    } catch (_) {
      return const Failure<MobileAuthSession?>(
        'Не удалось обновить профиль. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  @override
  Future<Result<MobileAuthSession>> refreshSession(String refreshToken) async {
    try {
      final epoch = _sessionStorage.epoch;
      final stored = await _sessionStorage.readSession();
      // Logout, a different account, or an unknown token: a stale caller must
      // not send any refresh token and must not touch the current session.
      if (stored == null || _sessionStorage.epoch != epoch) {
        return const Failure<MobileAuthSession>(_supersededMessage);
      }
      final String token;
      if (stored.refreshToken == refreshToken) {
        token = refreshToken;
      } else if (_sessionStorage.isRotatedOutFor(
          refreshToken, stored.user?.id)) {
        token = stored.refreshToken; // same account, newer rotation
      } else {
        return const Failure<MobileAuthSession>(_supersededMessage);
      }
      final outcome = await _refreshOnce(token, epoch);
      switch (outcome.kind) {
        case _RefreshKind.persisted:
          return Success<MobileAuthSession>(outcome.session!);
        case _RefreshKind.notPersisted:
          return const Failure<MobileAuthSession>(_persistFailureMessage);
        case _RefreshKind.superseded:
          return const Failure<MobileAuthSession>(_supersededMessage);
        case _RefreshKind.unauthorized:
        case _RefreshKind.displaced:
          final now = await _sessionStorage.readSession();
          if (now == null ||
              now.refreshToken != token ||
              _sessionStorage.epoch != epoch) {
            return const Failure<MobileAuthSession>(_supersededMessage);
          }
          await _sessionStorage.clearSession();
          if (outcome.kind == _RefreshKind.displaced) {
            onSessionDisplaced?.call(now);
          }
          return const Failure<MobileAuthSession>(
            'Сессия больше не действительна. Войдите снова.',
          );
        case _RefreshKind.failed:
          return const Failure<MobileAuthSession>(
            'Не удалось восстановить сессию. Попробуйте снова немного позже.',
          );
      }
    } on SessionPersistenceException {
      return const Failure<MobileAuthSession>(_persistFailureMessage);
    } catch (_) {
      return const Failure<MobileAuthSession>(
        'Не удалось восстановить сессию. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  // Single-flight: concurrent refreshes with the same token share one request,
  // so a rotating backend never sees the same refresh token twice.
  Future<_RefreshOutcome>? _refreshFlight;
  String? _refreshFlightToken;

  Future<_RefreshOutcome> _refreshOnce(String refreshToken, int epoch) {
    final running = _refreshFlight;
    if (running != null && _refreshFlightToken == refreshToken) return running;
    _refreshFlightToken = refreshToken;
    late final Future<_RefreshOutcome> flight;
    flight = _doRefresh(refreshToken, epoch).whenComplete(() {
      if (identical(_refreshFlight, flight)) {
        _refreshFlight = null;
        _refreshFlightToken = null;
      }
    });
    _refreshFlight = flight;
    return flight;
  }

  Future<_RefreshOutcome> _doRefresh(String refreshToken, int epoch) async {
    final response = await _refreshSessionResponse(refreshToken);
    if (response.isSuccess) {
      final body = response.jsonBody;
      if (body == null) return const _RefreshOutcome(_RefreshKind.failed);
      final session =
          TokenResponseDto.fromJson(body).toDomain(verifiedAt: DateTime.now());
      try {
        await _sessionStorage.saveSession(
          session,
          expectedEpoch: epoch,
          retainOnFailure: true,
        );
        _sessionStorage.markRotatedOut(refreshToken, session.user?.id);
        return _RefreshOutcome(_RefreshKind.persisted, session);
      } on SessionSupersededException {
        return const _RefreshOutcome(_RefreshKind.superseded);
      } on SessionPersistenceException {
        _sessionStorage.markRotatedOut(refreshToken, session.user?.id);
        return _RefreshOutcome(_RefreshKind.notPersisted, session);
      }
    }
    if (response.statusCode == 401) {
      // Auth V2: another account verified this number; the server tells a
      // previously valid but revoked refresh token apart by this one code.
      final error = response.jsonBody?['error'];
      if (error is Map && error['code'] == 'session_displaced') {
        return const _RefreshOutcome(_RefreshKind.displaced);
      }
      return const _RefreshOutcome(_RefreshKind.unauthorized);
    }
    return const _RefreshOutcome(_RefreshKind.failed);
  }

  @override
  Future<Result<MobileAuthUser>> getCurrentUser(String accessToken) async {
    try {
      final response = await _getCurrentUserResponse(accessToken);

      if (response.isSuccess) {
        final currentUser = _parseCurrentUser(response.jsonBody);
        if (currentUser != null) {
          return Success<MobileAuthUser>(currentUser);
        }
      }

      if (response.statusCode == 401) {
        return const Failure<MobileAuthUser>(
          'Сессия больше не действительна. Войдите снова.',
        );
      }

      return const Failure<MobileAuthUser>(
        'Не удалось загрузить профиль. Попробуйте снова немного позже.',
      );
    } catch (_) {
      return const Failure<MobileAuthUser>(
        'Не удалось загрузить профиль. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  @override
  Future<Result<void>> logout(MobileAuthSession session) async {
    try {
      final response = await _apiClient.postJson(
        '/auth/logout',
        body: const <String, dynamic>{},
        headers: buildMobileAuthAuthorizationHeader(session),
      );

      if (response.isSuccess || response.statusCode == 401) {
        await _sessionStorage.clearSession();
        return const Success<void>(null);
      }

      return const Failure<void>(
        'Не удалось завершить сеанс. Попробуйте снова немного позже.',
      );
    } catch (_) {
      return const Failure<void>(
        'Не удалось завершить сеанс. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  @override
  Future<void> clearSession() {
    return _sessionStorage.clearSession();
  }

  Future<ApiClientResponse> _refreshSessionResponse(String refreshToken) {
    return _apiClient.postJson(
      '/auth/refresh',
      body: {'refresh_token': refreshToken},
    );
  }

  Future<ApiClientResponse> _getCurrentUserResponse(String accessToken) {
    return _apiClient.getJson(
      '/auth/current-user',
      headers: {
        'Authorization': 'Bearer $accessToken',
      },
    );
  }

  Future<MobileAuthSession?> _storeTokenResponse(Object? jsonBody) async {
    if (jsonBody is! Map<String, dynamic>) {
      return null;
    }

    final session = TokenResponseDto.fromJson(
      jsonBody,
    ).toDomain(verifiedAt: DateTime.now());
    await _sessionStorage.saveSession(session);
    return session;
  }

  Future<Result<MobileAuthSession>> _submitEmailAuth({
    required String path,
    required String email,
    required String password,
    String? duplicateEmailMessage,
    String? invalidCredentialsMessage,
    required String fallbackMessage,
  }) async {
    try {
      final response = await _apiClient.postJson(
        path,
        body: {
          'email': email.trim(),
          'password': password,
        },
      );

      if (response.isSuccess) {
        final session = await _storeTokenResponse(response.jsonBody);
        if (session != null) {
          return Success<MobileAuthSession>(session);
        }
      }

      if (response.statusCode == 409 && duplicateEmailMessage != null) {
        return Failure<MobileAuthSession>(duplicateEmailMessage);
      }

      if (response.statusCode == 401 && invalidCredentialsMessage != null) {
        return Failure<MobileAuthSession>(invalidCredentialsMessage);
      }

      if (response.statusCode == 422) {
        return const Failure<MobileAuthSession>(
          'Проверьте почту и пароль.',
        );
      }

      return Failure<MobileAuthSession>(fallbackMessage);
    } on SessionPersistenceException {
      return const Failure<MobileAuthSession>(
        'Не удалось безопасно сохранить сессию на устройстве. Попробуйте снова.',
      );
    } catch (_) {
      return Failure<MobileAuthSession>(fallbackMessage);
    }
  }

  MobileAuthUser? _parseCurrentUser(Object? jsonBody) {
    if (jsonBody is! Map<String, dynamic>) {
      return null;
    }

    return MobileAuthUserDto.fromJson(jsonBody).toDomain();
  }
}

enum _RefreshKind {
  persisted,
  notPersisted,
  unauthorized,
  displaced,
  superseded,
  failed,
}

class _RefreshOutcome {
  const _RefreshOutcome(this.kind, [this.session]);

  final _RefreshKind kind;
  final MobileAuthSession? session;
}
