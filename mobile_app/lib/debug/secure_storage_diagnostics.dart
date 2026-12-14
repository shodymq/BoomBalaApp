// DEBUG-ONLY diagnostics for FL-P1-03 (Android secure-storage lifecycle).
//
// Logs ONLY facts and timings (operation, storage key NAME with any user id
// masked, outcome, duration, exception class + PlatformException code). It
// never logs a value, a token, a key, a phone or a password.
//
// Enabled only when BOTH hold: a debug build (kDebugMode, so tree-shaken out of
// profile/release) AND --dart-define=SECURE_STORAGE_DIAG=true. Nothing else in
// the app depends on this file except the two storage construction sites, which
// call [platformSecureStorage].
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const bool _diagRequested = bool.fromEnvironment(
  'SECURE_STORAGE_DIAG',
  defaultValue: false,
);

/// The plugin instance every storage site uses. In a debug build with
/// `SECURE_STORAGE_DIAG=true` it is wrapped by [DiagnosticSecureStorage].
FlutterSecureStorage platformSecureStorage() {
  const real = FlutterSecureStorage();
  if (kDebugMode && _diagRequested) return DiagnosticSecureStorage(real);
  return real;
}

final Stopwatch _sinceStart = Stopwatch()..start();

String _maskKey(String key) =>
    key.replaceAllMapped(RegExp(r'[0-9a-fA-F]{16,}'), (_) => '<id>');

class DiagnosticSecureStorage implements FlutterSecureStorage {
  DiagnosticSecureStorage(this._inner);

  final FlutterSecureStorage _inner;

  void _log(String op, String key, String outcome, int ms) {
    debugPrint(
      'SSDIAG t=${_sinceStart.elapsedMilliseconds}ms op=$op '
      'key=${_maskKey(key)} outcome=$outcome took=${ms}ms',
    );
  }

  Future<T> _timed<T>(
    String op,
    String key,
    Future<T> Function() run,
    String Function(T) describe,
  ) async {
    final w = Stopwatch()..start();
    _log(op, key, 'start', 0);
    try {
      final result = await run();
      _log(op, key, describe(result), w.elapsedMilliseconds);
      return result;
    } on PlatformException catch (e) {
      _log(op, key, 'PlatformException(code=${e.code})', w.elapsedMilliseconds);
      rethrow;
    } catch (e) {
      _log(op, key, 'exception(${e.runtimeType})', w.elapsedMilliseconds);
      rethrow;
    }
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      _timed(
        'write',
        key,
        () => _inner.write(
          key: key,
          value: value,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        ),
        (_) => 'ok(len=${value?.length ?? 0})',
      );

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      _timed(
        'read',
        key,
        () => _inner.read(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        ),
        (v) => v == null ? 'absent' : 'present(len=${v.length})',
      );

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) =>
      _timed(
        'delete',
        key,
        () => _inner.delete(
          key: key,
          iOptions: iOptions,
          aOptions: aOptions,
          lOptions: lOptions,
          webOptions: webOptions,
          mOptions: mOptions,
          wOptions: wOptions,
        ),
        (_) => 'ok',
      );

  @override
  dynamic noSuchMethod(Invocation invocation) {
    debugPrint('SSDIAG unexpected storage call ${invocation.memberName}');
    return super.noSuchMethod(invocation);
  }
}
