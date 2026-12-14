import 'package:flutter/foundation.dart';

import '../../domain/account_security.dart';

/// View-model of the single password re-confirmation sheet. The password is
/// handed straight to the repository and never kept here.
class PasswordReauthController extends ChangeNotifier {
  PasswordReauthController({
    required AccountSecurityRepository repository,
    required this.purpose,
    DateTime Function()? now,
  })  : _repository = repository,
        _now = now ?? DateTime.now;

  final AccountSecurityRepository _repository;
  final ReauthPurpose purpose;
  final DateTime Function() _now;

  bool _busy = false;
  String? _errorCode;
  DateTime? _blockedUntil;
  bool _disposed = false;

  bool get busy => _busy;
  String? get errorCode => _errorCode;

  /// Whole seconds until another attempt is allowed (server value), else 0.
  int get secondsLeft {
    final until = _blockedUntil;
    if (until == null) return 0;
    final left = until.difference(_now()).inSeconds + 1;
    return left > 0 ? left : 0;
  }

  bool get blocked => secondsLeft > 0;

  /// Returns the one-time proof, or null on failure (see [errorCode]). A second
  /// tap while a request is in flight is ignored.
  Future<ReauthProof?> submit(String password) async {
    if (_busy || blocked) return null;
    if (password.isEmpty) {
      _errorCode = 'validation_error';
      _notify();
      return null;
    }
    _busy = true;
    _errorCode = null;
    _notify();
    try {
      final proof = await _repository.reauthWithPassword(
        password: password,
        purpose: purpose,
      );
      _busy = false;
      _notify();
      return proof;
    } on AccountSecurityException catch (e) {
      _busy = false;
      _errorCode = e.code;
      final retry = e.retryAfterSeconds;
      if (e.code == 'rate_limited' && retry != null) {
        _blockedUntil = _now().add(Duration(seconds: retry));
      }
      _notify();
      return null;
    } catch (_) {
      _busy = false;
      _errorCode = 'network';
      _notify();
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
