import 'package:flutter/foundation.dart';

import '../../domain/sign_in_methods.dart';

/// State for the "Способы входа" screen. Visual part comes with the redesign;
/// this controller is the contract it binds to.
///
/// Fresh proofs are obtained by the caller (a new Google/Apple sign-in through
/// the existing Clerk token requesters, or a WhatsApp re-auth code) and passed
/// in, so this layer has no UI or SDK dependency.
class SignInMethodsController extends ChangeNotifier {
  SignInMethodsController({required SignInMethodsRepository repository})
      : _repository = repository;

  final SignInMethodsRepository _repository;

  SignInMethods? _methods;
  bool _loading = false;
  bool _busy = false;
  String? _errorCode;

  SignInMethods? get methods => _methods;
  bool get isLoading => _loading;

  /// A link/unlink is in flight; actions must be disabled.
  bool get isBusy => _busy;

  /// Last failure code for the UI to localise; null when the last action
  /// succeeded. `identity_belongs_to_other_account` means the method already
  /// opens a different Boom Bala account: nothing was merged.
  String? get errorCode => _errorCode;

  bool get hasLoadError => _methods == null && _errorCode != null;

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _errorCode = null;
    notifyListeners();
    try {
      _methods = await _repository.list();
    } on SignInMethodsException catch (e) {
      _errorCode = e.code;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Returns true when linked. [freshClerkSessionToken] must come from a new
  /// sign-in performed for this action; obtaining it may be cancelled by the
  /// user (the caller then simply does not call this).
  Future<bool> link(String freshClerkSessionToken) =>
      _run(() => _repository.linkClerk(freshClerkSessionToken));

  Future<bool> unlink(String identityId, SignInProof proof) {
    final current = _methods;
    if (current != null && !current.canUnlink(identityId)) {
      _errorCode = 'last_sign_in_method';
      notifyListeners();
      return Future.value(false);
    }
    return _run(() => _repository.unlink(identityId, proof));
  }

  Future<bool> changePhone({
    required String phone,
    required String verificationId,
    required String code,
    required String freshClerkSessionToken,
  }) =>
      _run(
        () => _repository.changePhone(
          phone: phone,
          verificationId: verificationId,
          code: code,
          freshClerkSessionToken: freshClerkSessionToken,
        ),
      );

  void clearError() {
    if (_errorCode == null) return;
    _errorCode = null;
    notifyListeners();
  }

  Future<bool> _run(Future<SignInMethods> Function() action) async {
    if (_busy) return false;
    _busy = true;
    _errorCode = null;
    notifyListeners();
    try {
      _methods = await action();
      return true;
    } on SignInMethodsException catch (e) {
      _errorCode = e.code;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
