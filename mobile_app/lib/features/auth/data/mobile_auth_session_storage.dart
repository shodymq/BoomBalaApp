import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/mobile_auth_session.dart';
import '../domain/mobile_auth_user.dart';

/// Raised when a session could not be CONFIRMED in secure storage.
///
/// The session may still be usable in this process (see
/// [MobileAuthSessionStorage.readSession]); callers must not report a
/// successful sign-in or refresh to the user as durable.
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

/// Stores the mobile session in Keychain/Keystore-backed secure storage.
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
  final bool? _allowMemoryFallback;

  MobileAuthSessionStorage({
    FlutterSecureStorage? secureStorage,
    bool? allowMemoryFallback,
    Duration? platformTimeout,
    List<Duration>? retryDelays,
  })  : _secureStorage = secureStorage,
        _allowMemoryFallback = allowMemoryFallback,
        _timeoutOverride = platformTimeout,
        _retryDelaysOverride = retryDelays;

  final Duration? _timeoutOverride;
  final List<Duration>? _retryDelaysOverride;
  FlutterSecureStorage? _secureStorage;

  FlutterSecureStorage get _platformStorage =>
      _secureStorage ??= const FlutterSecureStorage();

  /// In-memory stand-in for the platform storage exists only under
  /// `flutter test` (no platform channel responder). Never in an app build.
  bool get _memoryFallbackAllowed => _allowMemoryFallback ?? _isFlutterTest;

  Future<void> saveSession(MobileAuthSession session) async {
    final raw = jsonEncode(_encodeSession(session));
    _clearPending = false;
    if (await _writeConfirmed(raw)) {
      _unpersisted = null;
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_legacySessionKey);
      return;
    }
    // Keep the freshest (possibly rotated) tokens for this process only.
    _unpersisted = raw;
    throw const SessionPersistenceException(
      'Secure storage did not confirm the session write.',
      uncertain: true,
    );
  }

  Future<MobileAuthSession?> readSession() async {
    if (_clearPending) {
      // A logout could not confirm deletion yet: never resurrect the session.
      if (await _deleteConfirmed()) _clearPending = false;
      return null;
    }
    final pending = _unpersisted;
    if (pending != null) {
      if (await _writeConfirmed(pending)) _unpersisted = null;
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
    return raw == null ? null : _decodeSession(raw);
  }

  Future<void> clearSession() async {
    _unpersisted = null;
    _testFallbackValue = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_legacySessionKey);
    if (!_hasServicesBinding) return;
    // If deletion cannot be confirmed, remember it so readSession() keeps
    // returning "signed out" and retries, instead of restoring a revoked
    // session. Never throws: the server session is already revoked.
    _clearPending = !await _deleteConfirmed();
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
      try {
        await _platformStorage
            .write(key: _secureSessionKey, value: value)
            .timeout(_platformTimeout);
        return true;
      } on MissingPluginException {
        if (_memoryFallbackAllowed) {
          _testFallbackValue = value;
          return true;
        }
        return false; // no secure storage: never pretend it was saved
      } on TimeoutException {
        if (await _readBackEquals(value)) return true;
      } on PlatformException {
        if (await _readBackEquals(value)) return true;
      }
    }
    return false;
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
          .timeout(_platformTimeout);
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
      if ((phone == null && email == null) ||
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
        if (id != null && (userPhone != null || userEmail != null)) {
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
      );
    } catch (_) {
      return null;
    }
  }
}
