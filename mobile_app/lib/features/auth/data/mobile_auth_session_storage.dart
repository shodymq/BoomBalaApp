import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../debug/secure_storage_diagnostics.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/auth_state.dart';
import '../domain/mobile_auth_session.dart';
import '../domain/mobile_auth_user.dart';

/// Raised when a session could not be CONFIRMED in secure storage.
///
/// The session may still be usable in this process (see
/// [MobileAuthSessionStorage.readSession]); callers must not report a
/// successful sign-in or refresh to the user as durable.
/// Bound for a secure-storage session read (FL-P1-03: cold Keystore).
const Duration kSessionReadTimeout = Duration(seconds: 25);

class SessionPersistenceException implements Exception {
  const SessionPersistenceException(this.message, {this.uncertain = false});

  /// Safe, token-free description.
  final String message;

  /// True when the last attempt timed out and a read-back could not confirm
  /// either way.
  final bool uncertain;

  @override
  String toString() => 'SessionPersistenceException: $message';
}

/// The save was discarded because a logout or a different sign-in happened
/// while it was in flight. Nothing from the stale operation is kept.
class SessionSupersededException extends SessionPersistenceException {
  const SessionSupersededException()
    : super('The session changed while the operation was in flight.');
}

/// Stores the mobile session in Keychain/Keystore-backed secure storage.
///
/// Single source of truth for "the current session" inside the process:
/// every refresh/sync resolves the caller's (possibly stale) session through
/// [resolveCurrent], so an old refresh token is never sent after the backend
/// rotated it. Logout and a new sign-in bump [epoch]; any save that started
/// under an older epoch is discarded and undone.
///
/// Rules:
/// * [saveSession] completes only after the value is confirmed in secure
///   storage (successful write, or a read-back that equals the value after a
///   timeout/transient error). Otherwise it throws
///   [SessionPersistenceException]. Tokens are never written to
///   SharedPreferences; that blob is only a one-time legacy migration source.
/// * Refresh tokens are rotated by the backend, so a session that failed to
///   persist is kept in memory (never on disk) and re-tried on the next
///   [readSession]; it is not discarded.
/// * A failed or timed-out read never deletes the stored session.
class MobileAuthSessionStorage {
  static const _legacySessionKey = 'mobile_auth_session';
  static const _secureSessionKey = 'mobile_auth_session_v2';

  /// Bounded retry for writes: first attempt plus these delays.
  static const _retryDelays = <Duration>[
    Duration(milliseconds: 150),
    Duration(milliseconds: 400),
  ];

  String? _testFallbackValue;
  String? _unpersisted;
  bool _clearPending = false;
  int _epoch = 0;
  bool _signedOut = false;
  MobileAuthSession? _latest;
  Future<void> _tail = Future<void>.value();
  String? _latestRaw; // encoded form of _latest, for reconciliation
  // refresh token -> user id it belonged to (same-account rotation mapping).
  final Map<String, String?> _rotatedOut = <String, String?>{};
  final bool? _allowMemoryFallback;

  MobileAuthSessionStorage({
    FlutterSecureStorage? secureStorage,
    bool? allowMemoryFallback,
    Duration? platformTimeout,
    Duration? readTimeout,
    List<Duration>? retryDelays,
  }) : _secureStorage = secureStorage,
       _allowMemoryFallback = allowMemoryFallback,
       _timeoutOverride = platformTimeout,
       _readTimeoutOverride = readTimeout,
       _retryDelaysOverride = retryDelays;

  final Duration? _timeoutOverride;
  final Duration? _readTimeoutOverride;
  final List<Duration>? _retryDelaysOverride;
  FlutterSecureStorage? _secureStorage;

  FlutterSecureStorage get _platformStorage =>
      _secureStorage ??= platformSecureStorage();

  /// In-memory stand-in for the platform storage exists only under
  /// `flutter test` (no platform channel responder). Never in an app build.
  bool get _memoryFallbackAllowed => _allowMemoryFallback ?? _isFlutterTest;

  /// Runs [body] after every earlier storage mutation finished, so a late
  /// operation can never interleave with (or clean up after) a newer one.
  /// Epoch bumps happen BEFORE queuing, so an older queued operation sees it
  /// has been superseded and aborts or undoes itself.
  Future<T> _locked<T>(Future<T> Function() body) {
    final done = Completer<T>();
    final previous = _tail;
    _tail = done.future.then<void>((_) {}, onError: (_) {});
    previous.then((_) async {
      try {
        done.complete(await body());
      } catch (e, st) {
        done.completeError(e, st);
      }
    });
    return done.future;
  }

  /// Remembers that [token] (of [userId]) was replaced by a rotation in this
  /// process, so a stale caller can be mapped to the current session of the
  /// SAME account. Forgotten on every sign-in and logout.
  void markRotatedOut(String token, String? userId) {
    _rotatedOut.remove(token);
    _rotatedOut[token] = userId;
    if (_rotatedOut.length > 16) _rotatedOut.remove(_rotatedOut.keys.first);
  }

  /// True only if [token] was rotated out AND belonged to [userId]. A missing
  /// user id on either side is never treated as a match.
  bool isRotatedOutFor(String token, String? userId) =>
      userId != null &&
      _rotatedOut.containsKey(token) &&
      _rotatedOut[token] == userId;

  /// Bumped by every sign-in save and by [clearSession]. Refresh results carry
  /// the epoch they started under (see [saveSession]'s `expectedEpoch`).
  int get epoch => _epoch;

  /// Returns the session a refresh/sync must use instead of [caller]:
  /// * `null` after logout, or when a different account signed in since;
  /// * the newer in-process session (e.g. a rotated one that could not be
  ///   persisted yet) when [caller] is stale;
  /// * [caller] otherwise.
  MobileAuthSession? resolveCurrent(MobileAuthSession caller) {
    if (_signedOut) return null;
    final latest = _latest;
    if (latest == null) return caller;
    final a = latest.user?.id;
    final b = caller.user?.id;
    if (a != null && b != null && a != b) return null;
    return latest.verifiedAt.isAfter(caller.verifiedAt) ? latest : caller;
  }

  /// Persists [session] and completes only once secure storage confirmed it.
  ///
  /// * Sign-in saves (default) start a new epoch. If the save fails, nothing
  ///   is retained: a failed login can never authorise the app later.
  /// * Refresh/sync saves pass `expectedEpoch` and `retainOnFailure: true`.
  ///   The backend already rotated the refresh token, so on failure the fresh
  ///   session is kept in memory only (never on disk) and re-persisted by the
  ///   next [readSession]. If a logout/sign-in happened meanwhile
  ///   ([SessionSupersededException]) the write is undone and nothing is kept.
  Future<void> saveSession(
    MobileAuthSession session, {
    int? expectedEpoch,
    bool retainOnFailure = false,
  }) async {
    if (expectedEpoch != null && expectedEpoch != _epoch) {
      throw const SessionSupersededException();
    }
    final myEpoch = expectedEpoch ?? ++_epoch;
    if (expectedEpoch == null) _rotatedOut.clear(); // new sign-in: new chain
    final raw = jsonEncode(_encodeSession(session));
    return _locked<void>(() async {
      // Superseded while waiting for earlier operations: do not even write.
      if (myEpoch != _epoch) throw const SessionSupersededException();
      final confirmed = await _writeConfirmed(raw);
      if (myEpoch != _epoch) {
        // Logout or another sign-in won the race while the write was in
        // flight. Undo only what THIS operation wrote; never a newer value.
        if (confirmed) await _deleteIfStoredEquals(raw);
        throw const SessionSupersededException();
      }
      if (confirmed) {
        _unpersisted = null;
        _clearPending = false;
        _signedOut = false;
        _latest = session;
        _latestRaw = raw;
        final preferences = await SharedPreferences.getInstance();
        await preferences.remove(_legacySessionKey);
        return;
      }
      if (retainOnFailure) {
        _signedOut = false;
        _latest = session;
        _latestRaw = raw;
        _unpersisted = raw;
      }
      throw const SessionPersistenceException(
        'Secure storage did not confirm the session write.',
        uncertain: true,
      );
    });
  }

  /// Replaces the stored bundle with the server-issued replacement pair of the
  /// SAME account (V2 verification / phone change / password change).
  ///
  /// * [epochAtRequest] is [epoch] read BEFORE the request was sent. If a
  ///   logout, a sign-in, or another replacement happened meanwhile the answer
  ///   is stale and is dropped ([SessionSupersededException]), so a late
  ///   response of an older session never overwrites a newer bundle.
  /// * The epoch is bumped (like a new sign-in), so an in-flight refresh of the
  ///   OLD pair is superseded and can neither overwrite nor undo the new one;
  ///   every write is serialized by the storage queue.
  /// * The server already revoked the old pair, so on a failed disk write the
  ///   new session is kept in memory and re-persisted by the next read.
  Future<void> applyBundle(
    MobileAuthSession session, {
    required int epochAtRequest,
  }) async {
    if (epochAtRequest != _epoch) throw const SessionSupersededException();
    final current = _latest?.user?.id;
    final incoming = session.user?.id;
    if (current != null && incoming != null && current != incoming) {
      throw const SessionSupersededException();
    }
    _epoch++;
    _rotatedOut.clear();
    await saveSession(session, expectedEpoch: _epoch, retainOnFailure: true);
  }

  /// Caches a fresh server `authState` into the stored session WITHOUT touching
  /// the token pair or bumping the epoch. A stale answer (logout / sign-in /
  /// replacement meanwhile) is dropped.
  Future<MobileAuthSession> updateAuthState(
    AuthState authState, {
    required int epochAtRequest,
  }) async {
    if (epochAtRequest != _epoch) throw const SessionSupersededException();
    final current = await readSession();
    if (current == null || epochAtRequest != _epoch) {
      throw const SessionSupersededException();
    }
    final next = current.copyWith(authState: authState);
    await saveSession(
      next,
      expectedEpoch: epochAtRequest,
      retainOnFailure: true,
    );
    return next;
  }

  /// Set once at startup by the app: refreshes an (almost) expired session.
  /// Kept as a callback so the storage does not depend on the repository.
  Future<void> Function(MobileAuthSession session)? freshnessRefresher;

  /// How long before expiry a session counts as stale.
  static const staleMargin = Duration(seconds: 60);

  /// Like [readSession], but if the access token is expired (or about to be)
  /// it first runs [freshnessRefresher] (single-flight, rotation-safe) and
  /// returns the newest session. Without a refresher, with an unknown expiry,
  /// or when the refresh fails for network reasons it returns what is stored,
  /// so the request proceeds exactly as before. If the refresh proves the
  /// session invalid, the result is null (signed out).
  Future<MobileAuthSession?> readFreshSession() async {
    final session = await readSession();
    if (session == null) return null;
    final expiresAt = session.accessExpiresAt;
    final refresh = freshnessRefresher;
    if (expiresAt == null || refresh == null) return session;
    if (DateTime.now().isBefore(expiresAt.subtract(staleMargin))) {
      return session;
    }
    // A refresh does not bump the epoch (it saves with expectedEpoch); a
    // logout or a different sign-in does. A read that started under account A
    // must never come back carrying account B's tokens.
    final epochBefore = _epoch;
    final userBefore = session.user?.id;
    try {
      await refresh(session);
    } catch (_) {
      // Fall through: use whatever is stored.
    }
    final latest = await readSession();
    if (latest == null) return null;
    if (_epoch != epochBefore) return null;
    final userAfter = latest.user?.id;
    if (userBefore != null && userAfter != null && userBefore != userAfter) {
      return null;
    }
    return latest;
  }

  Future<MobileAuthSession?> readSession() async {
    // Fast path: nothing to repair, so a plain read needs no serialization
    // (reads never mutate). A logout/sign-in during the read wins.
    if (!_signedOut && !_clearPending && _unpersisted == null) {
      final cap = _epoch;
      final raw = await _readSecure();
      if (cap != _epoch) return null;
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = _decodeSession(raw);
        if (_latest == null && decoded != null) {
          _latest = decoded;
          _latestRaw = raw;
        }
        return decoded;
      }
      final preferences = await SharedPreferences.getInstance();
      final legacy = preferences.getString(_legacySessionKey);
      if (cap != _epoch) return null;
      if (legacy == null || legacy.trim().isEmpty) return null; // signed out
    }
    // Pending write/delete or legacy migration: these mutate, so serialize.
    return _locked(_readSessionLocked);
  }

  Future<MobileAuthSession?> _readSessionLocked() async {
    if (_signedOut) {
      if (_clearPending && await _deleteConfirmed()) _clearPending = false;
      return null;
    }
    if (_clearPending) {
      // A logout could not confirm deletion yet: never resurrect the session.
      if (await _deleteConfirmed()) _clearPending = false;
      return null;
    }
    final pending = _unpersisted;
    if (pending != null) {
      final cap = _epoch;
      final ok = await _writeConfirmed(pending);
      if (cap != _epoch) {
        if (ok) await _deleteIfStoredEquals(pending);
        return null;
      }
      if (ok) _unpersisted = null;
      return _decodeSession(pending);
    }
    var raw = await _readSecure();
    if (raw == null || raw.trim().isEmpty) {
      final preferences = await SharedPreferences.getInstance();
      final legacy = preferences.getString(_legacySessionKey);
      if (legacy != null && legacy.trim().isNotEmpty) {
        if (await _writeConfirmed(legacy)) {
          await preferences.remove(_legacySessionKey);
        }
        raw = legacy;
      }
    }
    final decoded = raw == null ? null : _decodeSession(raw);
    if (_latest == null && decoded != null) {
      _latest = decoded;
      _latestRaw = raw;
    }
    return decoded;
  }

  Future<void> clearSession() async {
    // State flips immediately (before queuing) so older queued operations
    // see they were superseded; the Keychain delete is serialized.
    _epoch++;
    _signedOut = true;
    _latest = null;
    _latestRaw = null;
    _unpersisted = null;
    _testFallbackValue = null;
    _rotatedOut.clear();
    final cap = _epoch;
    await _locked<void>(() async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_legacySessionKey);
      if (!_hasServicesBinding) return;
      // If deletion cannot be confirmed, remember it so readSession() keeps
      // returning "signed out" and retries, instead of restoring a revoked
      // session. Never throws: the server session is already revoked.
      final ok = await _deleteConfirmed();
      // A sign-in that started after this logout owns the storage now.
      if (cap == _epoch) _clearPending = !ok;
    });
  }

  /// Deletes the stored value only if it is still exactly [raw] (the value the
  /// caller wrote). A newer session written by someone else is never removed.
  Future<void> _deleteIfStoredEquals(String raw) async {
    try {
      final stored = await _platformStorage
          .read(key: _secureSessionKey)
          .timeout(_platformTimeout);
      if (stored == raw) await _deleteConfirmed();
    } catch (_) {
      // Cannot verify: leave the storage untouched rather than risk deleting
      // a newer session.
    }
  }

  /// Writes and confirms. Retries a bounded number of times; after a timeout
  /// or platform error it reads back, because the write may have landed.
  Future<bool> _writeConfirmed(String value) async {
    if (!_hasServicesBinding) {
      _testFallbackValue = value;
      return true;
    }
    final delays = _retryDelaysOverride ?? _retryDelays;
    for (var attempt = 0; attempt <= delays.length; attempt++) {
      if (attempt > 0) await Future<void>.delayed(delays[attempt - 1]);
      // Future.sync: a synchronous platform error must reach the try below.
      final native = Future<void>.sync(
        () => _platformStorage.write(key: _secureSessionKey, value: value),
      );
      try {
        await native.timeout(_platformTimeout);
        return true;
      } on MissingPluginException {
        if (_memoryFallbackAllowed) {
          _testFallbackValue = value;
          return true;
        }
        return false; // no secure storage: never pretend it was saved
      } on TimeoutException {
        // Dart stops waiting but the native call cannot be cancelled: it may
        // still land later, over a newer session. Reconcile when it does.
        unawaited(
          native.then<void>(
            (_) => _locked<void>(() => _reconcileLateWrite(value)),
            onError: (Object _) {},
          ),
        );
        if (await _readBackEquals(value)) return true;
      } on PlatformException {
        if (await _readBackEquals(value)) return true;
      }
    }
    return false;
  }

  /// An abandoned native write of [landed] finished after Dart gave up. Make
  /// the Keychain reflect the in-process truth again:
  /// * authoritative session equals [landed] -> nothing to do;
  /// * a different session is authoritative -> write it back;
  /// * nobody is authoritative (logged out, or a failed login) -> delete the
  ///   orphan so it can never be restored by a cold start.
  Future<void> _reconcileLateWrite(String landed) async {
    final authoritative = _signedOut ? null : _latestRaw;
    if (authoritative == landed) return;
    String? stored;
    try {
      stored = await _platformStorage
          .read(key: _secureSessionKey)
          .timeout(_platformTimeout);
    } catch (_) {
      // Cannot verify: be conservative about restoring anything.
      if (authoritative == null) {
        _clearPending = true;
      } else {
        _unpersisted = authoritative;
      }
      return;
    }
    if (stored != landed) return; // not our value on disk: leave it alone
    if (authoritative == null) {
      // Retry later (via readSession) if the delete cannot be confirmed.
      if (!await _deleteConfirmed()) _clearPending = true;
    } else if (!await _writeConfirmed(authoritative)) {
      _unpersisted = authoritative; // re-persisted by the next read
    }
  }

  Future<bool> _readBackEquals(String value) async {
    try {
      final stored = await _platformStorage
          .read(key: _secureSessionKey)
          .timeout(_platformTimeout);
      return stored == value;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _deleteConfirmed() async {
    final delays = _retryDelaysOverride ?? _retryDelays;
    for (var attempt = 0; attempt <= delays.length; attempt++) {
      if (attempt > 0) await Future<void>.delayed(delays[attempt - 1]);
      try {
        await _platformStorage
            .delete(key: _secureSessionKey)
            .timeout(_platformTimeout);
        return true;
      } on MissingPluginException {
        return _memoryFallbackAllowed;
      } on TimeoutException {
        // retry
      } on PlatformException {
        // retry
      }
    }
    return false;
  }

  Future<String?> _readSecure() async {
    if (!_hasServicesBinding) return _testFallbackValue;
    try {
      return await _platformStorage
          .read(key: _secureSessionKey)
          .timeout(_readTimeout);
    } on MissingPluginException {
      return _memoryFallbackAllowed ? _testFallbackValue : null;
    } on TimeoutException {
      return _testFallbackValue;
    } on PlatformException {
      // A read failure is not proof the credentials are gone; never delete.
      return null;
    }
  }

  bool get _hasServicesBinding {
    try {
      ServicesBinding.instance;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The short timeout exists only so unit tests (where the platform channel
  /// has no responder and would hang) fail fast. Debug and release builds use
  /// 2 s; a timed-out read never deletes the stored session.
  Duration get _platformTimeout =>
      _timeoutOverride ??
      (_isFlutterTest
          ? const Duration(milliseconds: 100)
          : const Duration(seconds: 2));

  /// FL-P1-03 (Android): the FIRST secure-storage read after a cold start (the
  /// process was killed) initialises the Keystore-backed cipher and measured
  /// 2.7-3.4 s on the emulator, past the 2 s write/delete bound. A read that is
  /// abandoned at 2 s returns "no session" and the user lands on the sign-in
  /// gate with a perfectly good session on disk. Reads are idempotent and the
  /// splash covers the wait, so they get a generous bound (25 s; measured 1.1-4.1 s normally, one 18 s outlier on a CPU-contended emulator); writes/deletes keep
  /// the short one (their lost-response reconciliation is built around it).
  Duration get _readTimeout =>
      _readTimeoutOverride ??
      _timeoutOverride ??
      (_isFlutterTest
          ? const Duration(milliseconds: 100)
          : kSessionReadTimeout);

  static bool get _isFlutterTest {
    if (kIsWeb) return false;
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  static Map<String, dynamic> _encodeSession(MobileAuthSession session) {
    return {
      'user': session.user == null
          ? null
          : {
              'id': session.user!.id,
              'phone': session.user!.phone,
              'email': session.user!.email,
            },
      'phone': session.phone,
      'email': session.email,
      'accessToken': session.accessToken,
      'refreshToken': session.refreshToken,
      'tokenType': session.tokenType,
      'accessExpiresAt': session.accessExpiresAt?.toIso8601String(),
      'refreshExpiresAt': session.refreshExpiresAt?.toIso8601String(),
      'verifiedAt': session.verifiedAt.toIso8601String(),
      // Optional cache (Auth V2). Not a source of truth: overwritten by every
      // sign-in, refresh and /auth/me. Old builds ignore the unknown key.
      if (session.authState != null) 'authState': session.authState!.toJson(),
    };
  }

  static MobileAuthSession? _decodeSession(String raw) {
    try {
      final json = jsonDecode(raw);
      if (json is! Map<String, dynamic>) return null;
      final phone = json['phone'] as String?;
      final email = json['email'] as String?;
      final accessToken = json['accessToken'] as String?;
      final refreshToken = json['refreshToken'] as String?;
      final tokenType = (json['tokenType'] as String?) ?? 'bearer';
      final accessExpiresAtRaw = json['accessExpiresAt'] as String?;
      final refreshExpiresAtRaw = json['refreshExpiresAt'] as String?;
      final verifiedAtRaw = json['verifiedAt'] as String?;
      // A V2 session in the `unverified` state has neither phone nor email,
      // so the account is identified by `user.id` (B8). A session is valid
      // with a user id OR a phone OR an email.
      final userJsonForId = json['user'];
      final userId = userJsonForId is Map<String, dynamic>
          ? userJsonForId['id']
          : null;
      final hasUserId = userId is String && userId.isNotEmpty;
      if ((!hasUserId && phone == null && email == null) ||
          accessToken == null ||
          refreshToken == null ||
          verifiedAtRaw == null) {
        return null;
      }

      MobileAuthUser? user;
      final userJson = json['user'];
      if (userJson is Map<String, dynamic>) {
        final id = userJson['id'] as String?;
        final userPhone = userJson['phone'] as String?;
        final userEmail = userJson['email'] as String?;
        if (id != null && id.isNotEmpty) {
          user = MobileAuthUser(id: id, phone: userPhone, email: userEmail);
        }
      }
      return MobileAuthSession(
        user: user,
        phone: phone,
        email: email,
        accessToken: accessToken,
        refreshToken: refreshToken,
        tokenType: tokenType,
        accessExpiresAt: accessExpiresAtRaw == null
            ? null
            : DateTime.parse(accessExpiresAtRaw),
        refreshExpiresAt: refreshExpiresAtRaw == null
            ? null
            : DateTime.parse(refreshExpiresAtRaw),
        verifiedAt: DateTime.parse(verifiedAtRaw),
        authState: AuthState.tryParse(json['authState']),
      );
    } catch (_) {
      return null;
    }
  }
}
