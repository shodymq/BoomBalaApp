import 'package:flutter/foundation.dart';

import '../../../auth/domain/password_rules.dart';
import '../../../auth/domain/phone_password_auth.dart';
import '../../domain/account_security.dart';

/// Password change (PROPOSED endpoint). On success the server issues a
/// replacement pair that the repository already stored atomically; the caller
/// adopts it into the auth controller.
class PasswordChangeController extends ChangeNotifier {
  PasswordChangeController({
    required AccountSecurityRepository repository,
    required this.policy,
    required void Function(BundleResult) onBundle,
    this.onOutcomeUnknown,
  })  : _repository = repository,
        _onBundle = onBundle;

  /// The answer was lost: the app does ONE bounded refresh/`/auth/me`; the
  /// mutation is never repeated.
  final Future<void> Function()? onOutcomeUnknown;

  final AccountSecurityRepository _repository;
  final PasswordPolicy policy;
  final void Function(BundleResult) _onBundle;

  bool _busy = false;
  String? _errorCode;
  bool _done = false;
  bool _disposed = false;

  bool get busy => _busy;
  String? get errorCode => _errorCode;
  bool get done => _done;

  /// Local checks only: no trimming, no normalization, no composition rules.
  PasswordProblem? validateNew(String value) =>
      PasswordRules.validate(value, policy);

  Future<bool> submit({
    required ReauthProof proof,
    required String newPassword,
  }) async {
    if (_busy || _done) return false;
    if (validateNew(newPassword) != null) {
      _errorCode = 'validation_error';
      _notify();
      return false;
    }
    _busy = true;
    _errorCode = null;
    _notify();
    try {
      final result = await _repository.changePassword(
        proof: proof,
        newPassword: newPassword,
      );
      _busy = false;
      _done = true;
      _onBundle(result);
      _notify();
      return true;
    } on AccountSecurityException catch (e) {
      _busy = false;
      _errorCode = e.code;
      _notify();
      if (e.outcomeUnknown) await onOutcomeUnknown?.call();
      return false;
    } catch (_) {
      _busy = false;
      _errorCode = 'network';
      _notify();
      return false;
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
