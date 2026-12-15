import '../../../security/domain/account_security.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/utils/result.dart';
import '../../domain/auth_state.dart';
import '../../domain/dev_login_repository.dart';
import '../../domain/kz_phone.dart';
import '../../domain/mobile_auth_repository.dart';
import '../../domain/mobile_auth_session.dart';
import '../../domain/otp_challenge.dart';
import '../../domain/password_rules.dart';
import '../../domain/phone_auth.dart';
import '../../domain/phone_password_auth.dart';
import '../../domain/recovery_handle.dart';

enum MobileAuthStatus {
  idle,
  loading,
  otpRequested,
  verifying,
  authenticated,
  unauthenticated,
  error,
}

/// Why the user landed on the sign-in screen without asking for it. Shown as a
/// plain sentence (Auth V2 builds only); never a technical error.
enum SessionEndReason {
  none,
  expired,
  displaced,
  reauthenticationRequired,
  passwordChanged,
}

class MobileAuthCancelledException implements Exception {
  const MobileAuthCancelledException();
}

class MobileAuthFlowException implements Exception {
  const MobileAuthFlowException(this.message);

  final String message;
}

/// Must outlast [kSessionReadTimeout]; see FL-P1-03.
const Duration kSessionRestoreTimeout = Duration(seconds: 28);

class MobileAuthController extends ChangeNotifier {
  MobileAuthController({
    required MobileAuthRepository repository,
    // Must outlast the storage read bound (25 s): a slower cold-start
    // Keystore read must not be mistaken for "no session" (FL-P1-03).
    Duration restoreTimeout = kSessionRestoreTimeout,
    Duration syncTimeout = const Duration(seconds: 8),
    bool Function()? devLoginAllowed,
    bool Function()? phoneSignInAllowed,
    PhonePasswordRepository? phonePasswordRepository,
    RecoveryHandleStore? recoveryHandleStore,
    bool Function()? phonePasswordAllowed,
  })  : _phonePassword = phonePasswordRepository,
        _handleStore = recoveryHandleStore,
        _phonePasswordAllowed = phonePasswordAllowed ?? _never,
        _devLoginAllowed = devLoginAllowed ?? _never,
        _phoneSignInAllowed = phoneSignInAllowed ?? _never,
        _repository = repository,
        _restoreTimeout = restoreTimeout,
        _syncTimeout = syncTimeout;

  final MobileAuthRepository _repository;
  final bool Function() _devLoginAllowed;
  final bool Function() _phoneSignInAllowed;
  static bool _never() => false;
  final Duration _restoreTimeout;
  final Duration _syncTimeout;
  // Auth V2 phone + password. Extends this controller (no second controller,
  // no second session store); inert unless the flag AND a repository exist.
  final PhonePasswordRepository? _phonePassword;
  final RecoveryHandleStore? _handleStore;
  final bool Function() _phonePasswordAllowed;
  PhoneV2Config _phoneV2Config = PhoneV2Config.disabled;
  PhonePasswordException? _phonePasswordError;
  bool _phonePasswordBusy = false;
  // Registration succeeded but the user has not confirmed saving the account
  // key yet: the session exists in storage, the app does not enter yet.
  MobileAuthSession? _sessionAwaitingHandleAck;
  String? _pendingRecoveryHandle;
  bool _sessionDisplaced = false;
  SessionEndReason _sessionEndReason = SessionEndReason.none;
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
      _phonePasswordBusy ||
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

  // ---- Auth V2: phone + password -------------------------------------------

  bool get canPhonePassword =>
      _phonePasswordAllowed() && _phonePassword != null;

  PhoneV2Config get phoneV2Config => _phoneV2Config;

  /// Last failed phone-password step (code only; the UI picks neutral text).
  PhonePasswordException? get phonePasswordError => _phonePasswordError;

  /// The account key to show once, right after registration.
  String? get pendingRecoveryHandle => _pendingRecoveryHandle;

  bool get awaitingRecoveryHandleAck => _sessionAwaitingHandleAck != null;

  /// Another account verified this number and the server revoked this
  /// session (`session_displaced`). Shown on the sign-in screen as its own
  /// state: sign back in with the account key and password.
  bool get sessionDisplaced => _sessionDisplaced;

  SessionEndReason get sessionEndReason => _sessionEndReason;

  /// A server-issued replacement pair of the same account (already persisted
  /// by the storage): swap it in without any screen change.
  void adoptReplacementSession(MobileAuthSession session) {
    if (_session == null && _sessionAwaitingHandleAck == null) return;
    if (_sessionAwaitingHandleAck != null) {
      _sessionAwaitingHandleAck = session;
    } else {
      _session = session;
    }
    _status = MobileAuthStatus.authenticated;
    notifyListeners();
  }

  /// The server said "sign in again" (`reauthenticationRequired`): clear the
  /// local session and go to the Gateway with a clear sentence.
  Future<void> endSession(SessionEndReason reason) async {
    _authOperationGeneration++;
    try {
      await _repository.clearSession();
    } catch (_) {}
    _isRestoringSession = false;
    _session = null;
    _sessionAwaitingHandleAck = null;
    _pendingRecoveryHandle = null;
    _pendingChallenge = null;
    _sessionEndReason = reason;
    _status = MobileAuthStatus.unauthenticated;
    notifyListeners();
  }

  /// After a mutation with an unknown outcome (timeout, lost response): ONE
  /// bounded sync (`/auth/me` or a single refresh) through the normal
  /// coordinator. A confirmed 401 ends the session; offline keeps it.
  bool _passwordChangeUnknown = false;

  /// A password-change answer was lost. ONE bounded sync decides: still valid
  /// -> the change did not happen; a confirmed 401 -> the old password is gone,
  /// the Gateway says "sign in with the new password". Never repeats the change.
  Future<void> reconcileAfterPasswordChange() async {
    _passwordChangeUnknown = true;
    try {
      await reconcileSession();
    } finally {
      _passwordChangeUnknown = false;
    }
  }

  Future<void> reconcileSession() async {
    final session = _session;
    if (session == null) return;
    final result = await _repository.syncSession(session);
    if (result is Success<MobileAuthSession?>) {
      final synced = result.data;
      if (synced != null) {
        _session = synced;
        notifyListeners();
      }
    }
  }

  void dismissSessionDisplaced() {
    if (!_sessionDisplaced) return;
    _sessionDisplaced = false;
    _sessionEndReason = SessionEndReason.none;
    notifyListeners();
  }

  /// Called by the repository right before [onSessionRevoked].
  void onSessionDisplaced(MobileAuthSession displaced) {
    final current = _session;
    if (current == null || current.accessToken != displaced.accessToken) {
      return;
    }
    _sessionDisplaced = true;
    _sessionEndReason = SessionEndReason.displaced;
  }

  void clearPhonePasswordError() {
    if (_phonePasswordError == null) return;
    _phonePasswordError = null;
    notifyListeners();
  }

  /// Loads the global, account-independent flow switches. On failure every
  /// flow stays hidden (fail closed) and the error code is reported.
  Future<void> loadPhoneV2Config() async {
    final repo = _phonePassword;
    if (!canPhonePassword || repo == null) return;
    try {
      _phoneV2Config = await repo.config();
      _phonePasswordError = null;
    } on PhonePasswordException catch (e) {
      _phoneV2Config = PhoneV2Config.disabled;
      _phonePasswordError = e;
    } catch (_) {
      _phoneV2Config = PhoneV2Config.disabled;
      _phonePasswordError = const PhonePasswordException('network');
    }
    notifyListeners();
  }

  Future<bool> signInWithPhonePassword({
    required String phone,
    required String password,
  }) {
    return _phonePasswordStep((repo) async {
      final normalized = normalizeKzMobile(phone);
      if (normalized == null || !_passwordOk(password)) {
        throw const PhonePasswordException('validation_error');
      }
      return _Adopt(await repo.login(phone: normalized, password: password));
    });
  }

  Future<bool> registerWithPhonePassword({
    required String phone,
    required String password,
    required String consentVersion,
    Map<String, Object?>? extras,
  }) {
    return _phonePasswordStep((repo) async {
      final normalized = normalizeKzMobile(phone);
      if (normalized == null ||
          !_passwordOk(password) ||
          consentVersion.trim().isEmpty) {
        throw const PhonePasswordException('validation_error');
      }
      final result = await repo.register(
        phone: normalized,
        password: password,
        consentVersion: consentVersion,
        extras: extras,
      );
      final handle = result.recoveryHandle;
      if (handle == null) return _Adopt(result.session);
      // Keep a local copy first; only then hold the app back for the ack.
      final userId = result.session.user?.id;
      if (userId != null) {
        try {
          await _handleStore?.save(userId, handle);
          await _handleStore?.setUnconfirmed(userId, true);
        } catch (_) {
          // The on-screen copy below is still shown; the user must save it.
        }
      }
      return _Adopt(result.session, handle: handle);
    });
  }

  Future<bool> resumeWithRecoveryHandle({
    required String recoveryHandle,
    required String password,
  }) {
    return _phonePasswordStep((repo) async {
      final handle = RecoveryHandleFormat.normalizeInput(recoveryHandle);
      // Checked locally (typo catcher) before any request is spent.
      if (!RecoveryHandleFormat.isValid(handle) || !_passwordOk(password)) {
        throw const PhonePasswordException('validation_error');
      }
      return _Adopt(
        await repo.resume(recoveryHandle: handle, password: password),
      );
    });
  }

  /// Applies the outcome of a session-replacing operation (password change,
  /// verification...): the pair is already stored; either swap it in or, when
  /// the server asked for it, go back to the Gateway.
  Future<void> applyBundleResult(BundleResult result) async {
    final session = result.session;
    if (session != null) {
      adoptReplacementSession(session);
    } else if (result.reauthenticationRequired) {
      await endSession(SessionEndReason.reauthenticationRequired);
    }
  }

  /// Caches a fresh server `authState` (capabilities, phone status) after a
  /// confirmed operation, in memory; the storage already holds it.
  void applyAuthState(AuthState state) {
    final current = _session;
    if (current == null) return;
    _session = current.copyWith(authState: state);
    notifyListeners();
  }

  /// A brand-new session obtained outside the Gateway (recovery, claim create);
  /// the storage already holds it as a new sign-in.
  void adoptSignedInSession(MobileAuthSession session) {
    _authOperationGeneration++;
    _session = session;
    _sessionAwaitingHandleAck = null;
    _pendingRecoveryHandle = null;
    _sessionEndReason = SessionEndReason.none;
    _phonePasswordError = null;
    _status = MobileAuthStatus.authenticated;
    notifyListeners();
  }

  bool _keyRotationBusy = false;
  PhonePasswordException? _keyRotationError;
  PhonePasswordException? get keyRotationError => _keyRotationError;
  bool get keyRotationBusy => _keyRotationBusy;

  /// Issues a NEW account key (`handle_rotate` proof). Returns the plaintext
  /// key for the one-time protected screen, or null on failure
  /// ([keyRotationError]). The local copy is replaced only after the server
  /// answered; a lost answer is never retried automatically.
  Future<String?> rotateAccountKey(ReauthProof proof) async {
    final repo = _phonePassword;
    final session = _session;
    if (!canPhonePassword || repo == null || session == null) {
      _keyRotationError = const PhonePasswordException('feature_unavailable');
      notifyListeners();
      return null;
    }
    if (_keyRotationBusy) return null;
    _keyRotationBusy = true;
    _keyRotationError = null;
    notifyListeners();
    try {
      final String value;
      try {
        value = proof.consume(ReauthPurpose.handleRotate, DateTime.now());
      } on AccountSecurityException {
        throw const PhonePasswordException('reauthentication_required');
      }
      final handle = await repo.rotateRecoveryHandle(reauthProof: value);
      final userId = session.user?.id;
      if (userId != null) {
        try {
          await _handleStore?.save(userId, handle);
          await _handleStore?.setUnconfirmed(userId, true);
        } catch (_) {
          // The on-screen copy is still shown; the user must save it.
        }
      }
      _keyRotationBusy = false;
      notifyListeners();
      return handle;
    } on PhonePasswordException catch (e) {
      _keyRotationBusy = false;
      _keyRotationError = e;
      notifyListeners();
      return null;
    } catch (_) {
      _keyRotationBusy = false;
      _keyRotationError = const PhonePasswordException('network');
      notifyListeners();
      return null;
    }
  }

  /// The user confirmed the account key is saved: let the app proceed (the
  /// existing onboarding/consent gate then runs as for any sign-in).
  void confirmRecoveryHandleSaved() {
    final session = _sessionAwaitingHandleAck;
    if (session == null) return;
    _clearUnconfirmed(session.user?.id);
    _sessionAwaitingHandleAck = null;
    _pendingRecoveryHandle = null;
    _session = session;
    _status = MobileAuthStatus.authenticated;
    notifyListeners();
  }

  bool _keyUnconfirmed = false;

  /// True when the account was registered (or its key re-issued) but the user
  /// never confirmed saving the key. Survives a killed app (flag only).
  bool get keyUnconfirmed => _keyUnconfirmed;

  Future<void> refreshKeyUnconfirmed() async {
    final id = (_session ?? _sessionAwaitingHandleAck)?.user?.id;
    var value = false;
    if (id != null) {
      try {
        value = await _handleStore?.isUnconfirmed(id) ?? false;
      } catch (_) {}
    }
    if (value != _keyUnconfirmed) {
      _keyUnconfirmed = value;
      notifyListeners();
    }
  }

  /// The locally kept copy of the key, for showing it again. Null if none.
  Future<String?> readStoredAccountKey() async {
    final id = _session?.user?.id;
    if (id == null) return null;
    try {
      return await _handleStore?.read(id);
    } catch (_) {
      return null;
    }
  }

  /// The user confirmed (again) that the key is saved.
  Future<void> acknowledgeAccountKeySaved() async {
    await _clearUnconfirmed(_session?.user?.id);
    if (_keyUnconfirmed) {
      _keyUnconfirmed = false;
      notifyListeners();
    }
  }

  Future<void> _clearUnconfirmed(String? id) async {
    if (id == null) return;
    try {
      await _handleStore?.setUnconfirmed(id, false);
    } catch (_) {}
  }

  bool _passwordOk(String password) =>
      PasswordRules.validate(password, _phoneV2Config.passwordPolicy) == null;

  /// One step at a time: a second tap while busy is ignored (no second
  /// request, no second Argon2 hash). Never retried automatically.
  Future<bool> _phonePasswordStep(
    Future<_Adopt> Function(PhonePasswordRepository repo) run,
  ) async {
    final repo = _phonePassword;
    if (!canPhonePassword || repo == null) {
      _phonePasswordError = const PhonePasswordException('feature_unavailable');
      notifyListeners();
      return false;
    }
    if (isBusy) return false;
    final generation = ++_authOperationGeneration;
    _phonePasswordBusy = true;
    _sessionDisplaced = false;
    _sessionEndReason = SessionEndReason.none;
    _phonePasswordError = null;
    _errorMessage = null;
    _pendingChallenge = null;
    _isRestoringSession = false;
    _status = MobileAuthStatus.loading;
    notifyListeners();
    try {
      final adopted = await run(repo);
      if (generation != _authOperationGeneration) return false;
      _phonePasswordBusy = false;
      if (adopted.handle != null) {
        _sessionAwaitingHandleAck = adopted.session;
        _pendingRecoveryHandle = adopted.handle;
        _status = MobileAuthStatus.unauthenticated;
      } else {
        _session = adopted.session;
        _status = MobileAuthStatus.authenticated;
      }
      notifyListeners();
      return true;
    } on PhonePasswordException catch (e) {
      if (generation != _authOperationGeneration) return false;
      _phonePasswordBusy = false;
      _phonePasswordError = e;
      _status = MobileAuthStatus.unauthenticated;
      notifyListeners();
      return false;
    } catch (_) {
      if (generation != _authOperationGeneration) return false;
      _phonePasswordBusy = false;
      _phonePasswordError = const PhonePasswordException('network');
      _status = MobileAuthStatus.unauthenticated;
      notifyListeners();
      return false;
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
    return (repository as PhoneSignInRepository).requestPhoneSignInCode(
      phone: phone,
      locale: locale,
    );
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
    final result =
        await (repository as PhoneSignInRepository).verifyPhoneSignIn(
      phone: phone,
      verificationId: verificationId,
      code: code,
    );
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
    if (_sessionEndReason != SessionEndReason.displaced) {
      _sessionEndReason = _passwordChangeUnknown
          ? SessionEndReason.passwordChanged
          : SessionEndReason.expired;
    }
    _status = MobileAuthStatus.unauthenticated;
    notifyListeners();
  }

  /// The server erased this account and revoked every session. Drop all local
  /// authentication state without a logout call (the session no longer exists).
  Future<void> onAccountDeleted() async {
    _authOperationGeneration++;
    final deletedId = _session?.user?.id;
    if (deletedId != null) {
      try {
        await _handleStore?.delete(deletedId);
      } catch (_) {}
    }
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

    // A just-registered user who has not confirmed the key yet can still sign
    // out: the pending session is revoked like any other.
    final session = _session ?? _sessionAwaitingHandleAck;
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
    _sessionAwaitingHandleAck = null;
    _pendingRecoveryHandle = null;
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

class _Adopt {
  const _Adopt(this.session, {this.handle});

  final MobileAuthSession session;
  final String? handle;
}
