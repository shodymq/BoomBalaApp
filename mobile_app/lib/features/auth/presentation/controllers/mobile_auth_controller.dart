import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/utils/result.dart';
import '../../domain/dev_login_repository.dart';
import '../../domain/mobile_auth_repository.dart';
import '../../domain/mobile_auth_session.dart';
import '../../domain/otp_challenge.dart';
import '../../domain/phone_auth.dart';
import '../../domain/stage_device_login_repository.dart';

enum MobileAuthStatus {
  idle,
  loading,
  otpRequested,
  verifying,
  authenticated,
  unauthenticated,
  error,
}

class MobileAuthCancelledException implements Exception {
  const MobileAuthCancelledException();
}

class MobileAuthFlowException implements Exception {
  const MobileAuthFlowException(this.message);

  final String message;
}

class MobileAuthController extends ChangeNotifier {
  MobileAuthController({
    required MobileAuthRepository repository,
    Duration restoreTimeout = const Duration(seconds: 2),
    Duration syncTimeout = const Duration(seconds: 8),
    bool Function()? devLoginAllowed,
    StageDeviceLoginRepository? stageDeviceLogin,
    bool Function()? stageDeviceLoginAllowed,
    bool Function()? phoneSignInAllowed,
  })  : _devLoginAllowed = devLoginAllowed ?? _never,
        _stageDeviceLogin = stageDeviceLogin,
        _stageDeviceLoginAllowed = stageDeviceLoginAllowed ?? _never,
        _phoneSignInAllowed = phoneSignInAllowed ?? _never,
        _repository = repository,
        _restoreTimeout = restoreTimeout,
        _syncTimeout = syncTimeout;

  final MobileAuthRepository _repository;
  final bool Function() _devLoginAllowed;
  final StageDeviceLoginRepository? _stageDeviceLogin;
  final bool Function() _stageDeviceLoginAllowed;
  StageDeviceLoginError? _stageDeviceLoginError;
  final bool Function() _phoneSignInAllowed;
  static bool _never() => false;
  final Duration _restoreTimeout;
  final Duration _syncTimeout;
  Future<void> Function(MobileAuthSession session)? _beforeLogout;
  MobileAuthStatus _status = MobileAuthStatus.idle;
  MobileAuthSession? _session;
  OtpChallenge? _pendingChallenge;
  String? _errorMessage;
  bool _isRefreshingProfile = false;
  bool _isLoggingOut = false;
  // F-01: the splash is shown only while the stored session is being
  // restored at startup. The controller is born restoring (the app always
  // runs bootstrap) and the flag is cleared when bootstrap finishes, whatever
  // the outcome. Sign-in progress never re-enters the splash.
  bool _isRestoringSession = true;
  int _authOperationGeneration = 0;

  MobileAuthStatus get status => _status;

  MobileAuthSession? get session => _session;

  OtpChallenge? get pendingChallenge => _pendingChallenge;

  String? get errorMessage => _errorMessage;

  bool get isAuthenticated => _session != null;

  bool get isRefreshingProfile => _isRefreshingProfile;

  bool get isLoggingOut => _isLoggingOut;

  /// F-01: true only while the startup restore can still produce a session. Any
  /// settled outcome (signed out, error) ends it, whatever path set it.
  bool get isRestoringSession =>
      _isRestoringSession &&
      _session == null &&
      (_status == MobileAuthStatus.idle || _status == MobileAuthStatus.loading);

  bool get isBusy =>
      _status == MobileAuthStatus.loading ||
      _status == MobileAuthStatus.verifying ||
      _isRefreshingProfile ||
      _isLoggingOut;

  /// Wires cross-cutting cleanup without creating a service-registry
  /// initialization cycle. This is called before auth bootstrap completes.
  void configureLogoutHooks({
    required Future<void> Function(MobileAuthSession session) beforeLogout,
  }) {
    _beforeLogout = beforeLogout;
  }

  Future<void> registerWithEmail({
    required String email,
    required String password,
  }) {
    return _authenticateWithEmail(
      _repository.registerWithEmail(
        email: _normalizeEmail(email),
        password: password,
      ),
    );
  }

  Future<void> loginWithEmail({
    required String email,
    required String password,
  }) {
    return _authenticateWithEmail(
      _repository.loginWithEmail(
        email: _normalizeEmail(email),
        password: password,
      ),
    );
  }

  Future<void> loginWithGoogleClerk({
    required Future<String> Function() requestSessionToken,
  }) async {
    return loginWithClerk(
      requestSessionToken: requestSessionToken,
      providerName: 'Google',
    );
  }

  Future<void> loginWithClerk({
    required Future<String> Function() requestSessionToken,
    required String providerName,
  }) async {
    if (isBusy) {
      return;
    }
    _errorMessage = null;
    _pendingChallenge = null;
    _status = MobileAuthStatus.loading;
    _isRestoringSession = false;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();

    try {
      final sessionToken = (await requestSessionToken()).trim();
      if (sessionToken.isEmpty) {
        _session = null;
        _errorMessage =
            'Не удалось получить сессию $providerName. Попробуйте снова.';
        _status = MobileAuthStatus.error;
        notifyListeners();
        return;
      }

      final result = await _repository.exchangeClerkSession(
        sessionToken: sessionToken,
      );

      if (result is Success<MobileAuthSession>) {
        _session = result.data;
        _status = MobileAuthStatus.authenticated;
        notifyListeners();
        return;
      }

      _session = null;
      _errorMessage = (result as Failure<MobileAuthSession>).message;
      _status = MobileAuthStatus.error;
      notifyListeners();
    } on MobileAuthCancelledException {
      // F-01: a dismissed Google/Apple sheet returns to the sign-in screen.
      _session = null;
      _errorMessage = null;
      _status = MobileAuthStatus.unauthenticated;
      notifyListeners();
    } on MobileAuthFlowException catch (error) {
      _session = null;
      _errorMessage = error.message;
      _status = MobileAuthStatus.error;
      notifyListeners();
    } catch (_) {
      _session = null;
      _errorMessage = 'Не удалось войти через $providerName. Попробуйте снова.';
      _status = MobileAuthStatus.error;
      notifyListeners();
    }
  }

  Future<void> bootstrap() async {
    final operationGeneration = ++_authOperationGeneration;
    debugPrint('[AUTH] bootstrap started');
    _isRestoringSession = true;
    _status = MobileAuthStatus.loading;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();

    try {
      debugPrint('[AUTH] session storage read started');
      final restoredSession = await _repository.restoreSession().timeout(
            _restoreTimeout,
          );
      debugPrint(
        '[AUTH] session storage result: hasSession=${restoredSession != null}',
      );

      // A login/request started while storage was being read owns the newer
      // auth state. Never let this stale bootstrap overwrite it.
      if (operationGeneration != _authOperationGeneration) {
        debugPrint('[AUTH] bootstrap result ignored: auth state superseded');
        return;
      }

      _pendingChallenge = null;
      _errorMessage = null;

      if (restoredSession == null) {
        _session = null;
        debugPrint('[AUTH] state -> unauthenticated');
        _status = MobileAuthStatus.unauthenticated;
        return;
      }

      // A locally restored session is enough to render the app. Backend
      // validation is deliberately a soft sync so a timeout, offline device,
      // or transient 5xx cannot log a returning user out or hold the splash.
      _session = restoredSession;
      _status = MobileAuthStatus.authenticated;
      debugPrint('[AUTH] local session restored; state -> authenticated');
      notifyListeners();
      unawaited(_softSyncSession(restoredSession, operationGeneration));
    } catch (error) {
      debugPrint('[AUTH] bootstrap failed: $error');
      if (operationGeneration != _authOperationGeneration) {
        debugPrint('[AUTH] bootstrap failure ignored: auth state superseded');
        return;
      }
      // A storage read failure is not proof that credentials are invalid.
      // Keep the safe unauthenticated state and let the user retry/login;
      // never erase persisted credentials on an infrastructure error.
      _session = null;
      _pendingChallenge = null;
      _errorMessage = null;
      _status = MobileAuthStatus.unauthenticated;
      debugPrint('[AUTH] state -> unauthenticated');
    } finally {
      // Restore is over in every outcome; leaving this set would hold the
      // splash forever (F-01).
      _isRestoringSession = false;
      if (operationGeneration == _authOperationGeneration) {
        _isRefreshingProfile = false;
        _isLoggingOut = false;
        debugPrint('[AUTH] bootstrap finished');
      } else {
        debugPrint('[AUTH] bootstrap finish ignored: auth state superseded');
      }
      notifyListeners();
    }
  }

  Future<void> _softSyncSession(
    MobileAuthSession restoredSession,
    int operationGeneration,
  ) async {
    debugPrint('[AUTH] background current-user sync started');
    try {
      final syncResult =
          await _repository.syncSession(restoredSession).timeout(_syncTimeout);

      // A logout or a fresh login supersedes this background request.
      if (operationGeneration != _authOperationGeneration ||
          _session?.accessToken != restoredSession.accessToken) {
        debugPrint('[AUTH] background sync ignored: session superseded');
        return;
      }

      if (syncResult is Success<MobileAuthSession?>) {
        final syncedSession = syncResult.data;
        if (syncedSession == null) {
          // The repository returns null only for a confirmed invalid session
          // (for example, refresh-token 401). Other transport failures are
          // represented as Failure and preserve the current session.
          _session = null;
          _status = MobileAuthStatus.unauthenticated;
          _pendingChallenge = null;
          notifyListeners();
          debugPrint('[AUTH] background sync confirmed invalid session');
          return;
        }

        _session = syncedSession;
        _status = MobileAuthStatus.authenticated;
        notifyListeners();
        debugPrint('[AUTH] background current-user sync success');
        return;
      }

      debugPrint(
        '[AUTH] background current-user sync unavailable: '
        '${(syncResult as Failure<MobileAuthSession?>).message}',
      );
    } catch (error) {
      // Keep the locally restored session on timeout, offline, and 5xx.
      debugPrint('[AUTH] background current-user sync skipped: $error');
    }
  }

  Future<void> requestOtp(String rawPhone) async {
    final operationGeneration = ++_authOperationGeneration;
    final validationMessage = validatePhoneInput(rawPhone);
    if (validationMessage != null) {
      _errorMessage = validationMessage;
      _status = MobileAuthStatus.error;
      notifyListeners();
      return;
    }
    final phone = normalizePhone(rawPhone);

    _errorMessage = null;
    _status = MobileAuthStatus.loading;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();

    final result = await _repository.requestOtp(phone);

    if (operationGeneration != _authOperationGeneration) {
      return;
    }

    if (result is Success<OtpChallenge>) {
      _pendingChallenge = result.data;
      _status = MobileAuthStatus.otpRequested;
      notifyListeners();
      return;
    }

    _errorMessage = (result as Failure<OtpChallenge>).message;
    _status = MobileAuthStatus.error;
    notifyListeners();
  }

  Future<void> verifyOtp(String rawCode) async {
    final challenge = _pendingChallenge;
    final code = rawCode.trim();

    if (challenge == null) {
      _errorMessage = 'Сначала запросите код для входа.';
      _status = MobileAuthStatus.error;
      notifyListeners();
      return;
    }

    final validationMessage = validateOtpCode(code);
    if (validationMessage != null) {
      _errorMessage = validationMessage;
      _status = MobileAuthStatus.error;
      notifyListeners();
      return;
    }

    _errorMessage = null;
    final operationGeneration = ++_authOperationGeneration;
    _status = MobileAuthStatus.verifying;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();

    final result = await _repository.verifyOtp(
      phone: challenge.phone,
      code: code,
      verificationId: challenge.verificationId,
    );

    if (operationGeneration != _authOperationGeneration) {
      return;
    }

    if (result is Success<MobileAuthSession>) {
      _session = result.data;
      _pendingChallenge = null;
      _status = MobileAuthStatus.authenticated;
      notifyListeners();
      return;
    }

    _errorMessage = (result as Failure<MobileAuthSession>).message;
    _status = MobileAuthStatus.error;
    notifyListeners();
  }

  /// True only when the client configuration allows dev login AND the
  /// repository can perform it. Production wiring never passes a gate that
  /// returns true (see AppEnvironment.isDevLoginAvailable).
  bool get canDevLogin =>
      _devLoginAllowed() && _repository is DevLoginRepository;

  /// Local-development login with a one-time credential. Produces the same
  /// session as normal auth, so refresh, logout and restore are unchanged.
  Future<void> loginWithDevCredential({
    required String phone,
    required String verificationId,
    required String credential,
  }) async {
    final repository = _repository;
    if (!canDevLogin || repository is! DevLoginRepository) {
      _errorMessage = 'Dev-вход недоступен в этой сборке.';
      _status = MobileAuthStatus.error;
      notifyListeners();
      return;
    }
    if (isBusy) return;
    _errorMessage = null;
    _pendingChallenge = null;
    final generation = ++_authOperationGeneration;
    _status = MobileAuthStatus.verifying;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();

    final result = await (repository as DevLoginRepository).devLogin(
      phone: phone.trim(),
      verificationId: verificationId.trim(),
      credential: credential.trim(),
    );
    if (generation != _authOperationGeneration) return;
    if (result is Success<MobileAuthSession>) {
      _session = result.data;
      _status = MobileAuthStatus.authenticated;
      notifyListeners();
      return;
    }
    _errorMessage = (result as Failure<MobileAuthSession>).message;
    _status = MobileAuthStatus.error;
    notifyListeners();
  }

  /// Closed iPhone staging only: the build gate (see
  /// AppEnvironment.isStageDeviceLoginAvailable) AND an injected repository.
  bool get canStageDeviceLogin =>
      _stageDeviceLogin != null && _stageDeviceLoginAllowed();

  /// Typed cause of the last failed tester sign-in (null after success or
  /// before any attempt).
  StageDeviceLoginError? get stageDeviceLoginError => _stageDeviceLoginError;

  /// Public key for the one-time out-of-band registration. Does not change
  /// the auth state. With [create], creates the key when absent.
  Future<Result<String>> stageDevicePublicKey({bool create = false}) async {
    final repository = _stageDeviceLogin;
    if (!canStageDeviceLogin || repository == null) {
      return const Failure<String>('Вход тестировщика недоступен в этой сборке.');
    }
    return repository.stageDevicePublicKey(create: create);
  }

  /// One-tap "Войти как тестировщик". Produces the normal session, so
  /// refresh, logout and restore are unchanged. A failure never touches an
  /// existing session, and an authenticated controller is left as it is.
  Future<void> loginWithStageDevice() async {
    final repository = _stageDeviceLogin;
    if (!canStageDeviceLogin || repository == null) {
      _errorMessage = 'Вход тестировщика недоступен в этой сборке.';
      _status = MobileAuthStatus.error;
      notifyListeners();
      return;
    }
    if (isBusy || isAuthenticated) return;
    _errorMessage = null;
    _stageDeviceLoginError = null;
    _pendingChallenge = null;
    final generation = ++_authOperationGeneration;
    _status = MobileAuthStatus.verifying;
    _isRestoringSession = false;
    notifyListeners();

    final result = await repository.loginWithStageDevice();
    if (generation != _authOperationGeneration) return;
    if (result is Success<MobileAuthSession>) {
      _session = result.data;
      _status = MobileAuthStatus.authenticated;
      notifyListeners();
      return;
    }
    final failure = result as Failure<MobileAuthSession>;
    _stageDeviceLoginError = failure is StageDeviceLoginFailure<MobileAuthSession>
        ? failure.error
        : StageDeviceLoginError.unexpected;
    _errorMessage = failure.message;
    _status = MobileAuthStatus.error;
    notifyListeners();
  }

  /// WhatsApp-code sign-in is offered only when the build enables it and the
  /// repository supports it. Google/Apple stay available independently.
  bool get canPhoneSignIn =>
      _phoneSignInAllowed() && _repository is PhoneSignInRepository;

  Future<OtpChallenge> requestPhoneSignInCode({
    required String phone,
    required String locale,
  }) {
    final repository = _repository;
    if (!canPhoneSignIn || repository is! PhoneSignInRepository) {
      throw const PhoneAuthException('phone_auth_disabled');
    }
    return (repository as PhoneSignInRepository)
        .requestPhoneSignInCode(phone: phone, locale: locale);
  }

  /// Throws [PhoneAuthException] on a rejected or failed step so the sheet can
  /// show a localised message; on success the session is adopted like any
  /// other sign-in.
  Future<void> verifyPhoneSignIn({
    required String phone,
    required String verificationId,
    required String code,
  }) async {
    final repository = _repository;
    if (!canPhoneSignIn || repository is! PhoneSignInRepository) {
      throw const PhoneAuthException('phone_auth_disabled');
    }
    final generation = ++_authOperationGeneration;
    final result = await (repository as PhoneSignInRepository)
        .verifyPhoneSignIn(
            phone: phone, verificationId: verificationId, code: code);
    if (generation != _authOperationGeneration) return;
    if (result is Success<MobileAuthSession>) {
      _session = result.data;
      _pendingChallenge = null;
      _errorMessage = null;
      _status = MobileAuthStatus.authenticated;
      notifyListeners();
      return;
    }
    throw const PhoneAuthException('bad_response');
  }

  Future<void> resendOtp() async {
    final challenge = _pendingChallenge;
    if (challenge == null) {
      return;
    }

    await requestOtp(challenge.phone);
  }

  /// A background refresh proved [revoked] invalid and storage is already
  /// cleared. Align the UI state, but only if this controller still holds that
  /// very session: a newer login, or a logout in progress, owns the state.
  void onSessionRevoked(MobileAuthSession revoked) {
    final current = _session;
    if (current == null ||
        _isLoggingOut ||
        current.accessToken != revoked.accessToken) {
      return;
    }
    _authOperationGeneration++;
    _isRestoringSession = false;
    _session = null;
    _pendingChallenge = null;
    _status = MobileAuthStatus.unauthenticated;
    notifyListeners();
  }

  /// The server erased this account and revoked every session. Drop all local
  /// authentication state without a logout call (the session no longer exists).
  Future<void> onAccountDeleted() async {
    _authOperationGeneration++;
    await _repository.clearSession();
    _isRestoringSession = false;
    _session = null;
    _pendingChallenge = null;
    _errorMessage = null;
    _isLoggingOut = false;
    _status = MobileAuthStatus.unauthenticated;
    notifyListeners();
  }

  Future<void> refreshProfile() async {
    final session = _session;
    if (session == null || _isRefreshingProfile || _isLoggingOut) {
      return;
    }

    final operationGeneration = ++_authOperationGeneration;

    _errorMessage = null;
    _isRefreshingProfile = true;
    notifyListeners();

    final result = await _repository.syncSession(session);

    if (operationGeneration != _authOperationGeneration) {
      return;
    }

    if (result is Success<MobileAuthSession?>) {
      _session = result.data;
      _pendingChallenge = null;
      _status = _session == null
          ? MobileAuthStatus.unauthenticated
          : MobileAuthStatus.authenticated;
      _isRefreshingProfile = false;
      notifyListeners();
      return;
    }

    _errorMessage = (result as Failure<MobileAuthSession?>).message;
    _status = MobileAuthStatus.error;
    _isRefreshingProfile = false;
    notifyListeners();
  }

  Future<void> logout() async {
    if (_isLoggingOut) {
      return;
    }

    _isLoggingOut = true;
    _errorMessage = null;
    notifyListeners();

    final session = _session;
    if (session != null && _beforeLogout != null) {
      try {
        await _beforeLogout!(session);
      } catch (_) {
        // Push cleanup is best-effort and must never trap the user in the app.
      }
    }
    final result = session == null
        ? const Success<void>(null)
        : await _repository.logout(session);

    // Offline or server error: the user asked to sign out, so local tokens
    // are dropped anyway. The server session then simply expires; the
    // message tells the user what happened.
    final serverError = result is Failure<void>
        ? 'Вы вышли на этом устройстве, но сервер не подтвердил выход. '
            'Сеанс завершится автоматически.'
        : null;

    try {
      await _repository.clearSession();
    } catch (_) {
      // Storage failure must not keep the user signed in on screen.
    }
    _authOperationGeneration++;
    // A definite signed-out state: a bootstrap still in flight is superseded.
    _isRestoringSession = false;
    _session = null;
    _pendingChallenge = null;
    _errorMessage = serverError;
    _status = MobileAuthStatus.unauthenticated;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();
  }

  Future<void> _authenticateWithEmail(
    Future<Result<MobileAuthSession>> request,
  ) async {
    _errorMessage = null;
    _pendingChallenge = null;
    _isRestoringSession = false;
    _status = MobileAuthStatus.loading;
    _isRefreshingProfile = false;
    _isLoggingOut = false;
    notifyListeners();

    try {
      final result = await request;

      if (result is Success<MobileAuthSession>) {
        _session = result.data;
        _status = MobileAuthStatus.authenticated;
        notifyListeners();
        return;
      }

      _session = null;
      _errorMessage = (result as Failure<MobileAuthSession>).message;
      _status = MobileAuthStatus.error;
      notifyListeners();
    } catch (_) {
      _session = null;
      _errorMessage =
          'Не удалось войти. Проверьте интернет и попробуйте снова.';
      _status = MobileAuthStatus.error;
      notifyListeners();
    }
  }

  void editPhone() {
    _pendingChallenge = null;
    _errorMessage = null;
    _status = _session == null
        ? MobileAuthStatus.unauthenticated
        : MobileAuthStatus.authenticated;
    notifyListeners();
  }

  void clearError() {
    if (_status != MobileAuthStatus.error) {
      return;
    }

    _errorMessage = null;
    _status = _session != null
        ? MobileAuthStatus.authenticated
        : _pendingChallenge != null
            ? MobileAuthStatus.otpRequested
            : MobileAuthStatus.unauthenticated;
    notifyListeners();
  }

  String maskPhone(String phone) {
    final normalized = normalizePhone(phone);
    if (normalized.length < 8) {
      return normalized;
    }

    return '${normalized.substring(0, 4)} ${normalized.substring(4, 7)} *** ** ${normalized.substring(normalized.length - 2)}';
  }

  String normalizePhone(String value) {
    return _normalizePhone(value);
  }

  String? validatePhoneInput(String? value) {
    if ((value ?? '').trim().isEmpty) {
      return 'Введите номер телефона.';
    }

    if (!_isValidPhone(_normalizePhone(value!))) {
      return 'Введите номер в формате +7 777 123 45 67.';
    }

    return null;
  }

  String? validateOtpCode(String? value) {
    if ((value ?? '').trim().isEmpty) {
      return 'Введите 6-значный код из консоли backend.';
    }

    if (!_isValidCode((value ?? '').trim())) {
      return 'Введите 6 цифр без лишних символов.';
    }

    return null;
  }

  String? validateEmailInput(String? value) {
    final email = _normalizeEmail(value ?? '');
    if (email.isEmpty) {
      return 'Введите электронную почту.';
    }

    if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return 'Введите корректную электронную почту.';
    }

    return null;
  }

  String? validatePasswordInput(String? value) {
    final password = value ?? '';
    if (password.isEmpty) {
      return 'Введите пароль.';
    }

    if (password.length < 8) {
      return 'Пароль должен быть не короче 8 символов.';
    }

    return null;
  }

  String? validatePasswordConfirmation({
    required String? password,
    required String? confirmation,
  }) {
    final repeatedPassword = confirmation ?? '';
    if (repeatedPassword.isEmpty) {
      return 'Повторите пароль.';
    }

    if (repeatedPassword.length < 8) {
      return 'Пароль должен быть не короче 8 символов.';
    }

    if ((password ?? '') != repeatedPassword) {
      return 'Пароли не совпадают.';
    }

    return null;
  }

  bool _isValidPhone(String phone) {
    return RegExp(r'^\+7\d{10}$').hasMatch(phone);
  }

  bool _isValidCode(String code) {
    return RegExp(r'^\d{6}$').hasMatch(code);
  }

  String _normalizePhone(String value) {
    var digits = value.replaceAll(RegExp(r'\D'), '');

    if (digits.isEmpty) {
      return '';
    }

    if (digits.startsWith('8')) {
      digits = '7${digits.substring(1)}';
    } else if (!digits.startsWith('7')) {
      digits = '7$digits';
    }

    if (digits.length > 11) {
      digits = digits.substring(0, 11);
    }

    return '+$digits';
  }

  String _normalizeEmail(String value) {
    return value.trim().toLowerCase();
  }
}
