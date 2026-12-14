import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../../core/utils/result.dart';
import '../../../auth/presentation/controllers/mobile_auth_controller.dart';
import '../../../profile/domain/user_profile.dart';
import '../../domain/onboarding_completion.dart';
import '../../domain/onboarding_repository.dart';

enum OnboardingStatus { idle, loading, required, complete, submitting, error }

class OnboardingController extends ChangeNotifier {
  OnboardingController({
    required MobileAuthController authController,
    required OnboardingRepository repository,
  })  : _authController = authController,
        _repository = repository {
    _authController.addListener(_handleAuthChanged);
    if (_authController.isAuthenticated) {
      unawaited(load());
    }
  }

  final MobileAuthController _authController;
  final OnboardingRepository _repository;

  OnboardingStatus _status = OnboardingStatus.idle;
  String? _errorMessage;
  OnboardingCompletion? _completion;
  bool _requestInFlight = false;
  String? _loadedAccountId;
  String? _completedAccountId;
  int _operationGeneration = 0;

  OnboardingStatus get status => _status;
  String? get errorMessage => _errorMessage;
  OnboardingCompletion? get completion => _completion;
  bool get isRequired => _status == OnboardingStatus.required;
  bool get isComplete => _status == OnboardingStatus.complete;

  /// FL-UX-02: the app (and push registration) may open only once the server
  /// has confirmed onboarding/consent is complete. Idle, loading and error
  /// are NOT completion: treating them as "not required" let a new account
  /// reach Home without consent while the profile read was pending or failed.
  bool get blocksApp => _status != OnboardingStatus.complete;
  bool get isLoading => _status == OnboardingStatus.loading;
  bool get isSubmitting => _status == OnboardingStatus.submitting;

  Future<void> load() async {
    if (!_authController.isAuthenticated || _requestInFlight) return;
    final requestedAccountId = _accountId;
    final generation = ++_operationGeneration;
    _requestInFlight = true;
    _status = OnboardingStatus.loading;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _repository.fetchProfile();
      // An account transition can happen while the request is in flight.
      // Never apply the previous account's response to the new session.
      if (!_isCurrentOperation(generation, requestedAccountId)) {
        return;
      }
      if (result is Success<UserProfile>) {
        final profile = result.data;
        _loadedAccountId = requestedAccountId;
        // Onboarding never becomes incomplete again for the same account, so
        // a later contradicting response must not push a known-registered
        // user back to onboarding.
        final knownComplete = _completedAccountId != null &&
            _completedAccountId == requestedAccountId;
        _status = profile.onboardingCompleted || knownComplete
            ? OnboardingStatus.complete
            : OnboardingStatus.required;
        if (_status == OnboardingStatus.complete) {
          _completedAccountId = requestedAccountId;
        }
      } else {
        _status = OnboardingStatus.error;
        _errorMessage = (result as Failure<UserProfile>).message;
      }
    } catch (_) {
      if (_isCurrentOperation(generation, requestedAccountId)) {
        _status = OnboardingStatus.error;
        _errorMessage = 'Не удалось загрузить профиль. Попробуйте снова.';
      }
    } finally {
      if (_isCurrentOperation(generation, requestedAccountId)) {
        _requestInFlight = false;
        notifyListeners();
      }
    }
  }

  Future<bool> complete({
    required String firstName,
    required List<OnboardingChildDraft> children,
    required String privacyConsentVersion,
    String? childConsentVersion,
  }) async {
    if (_requestInFlight || !_authController.isAuthenticated) return false;
    final requestedAccountId = _accountId;
    final generation = ++_operationGeneration;
    _requestInFlight = true;
    _status = OnboardingStatus.submitting;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _repository.complete(
        firstName: firstName,
        children: children,
        privacyConsentVersion: privacyConsentVersion,
        childConsentVersion: childConsentVersion,
      );
      if (!_isCurrentOperation(generation, requestedAccountId)) return false;
      if (result is Success<OnboardingCompletion>) {
        _completion = result.data;
        _loadedAccountId = _accountId;
        _completedAccountId = _accountId;
        _status = OnboardingStatus.complete;
        return true;
      }
      _status = OnboardingStatus.required;
      _errorMessage = (result as Failure).message;
      return false;
    } catch (_) {
      if (_isCurrentOperation(generation, requestedAccountId)) {
        _status = OnboardingStatus.required;
        _errorMessage = 'Не удалось сохранить профиль. Попробуйте снова.';
      }
      return false;
    } finally {
      if (_isCurrentOperation(generation, requestedAccountId)) {
        _requestInFlight = false;
        notifyListeners();
      }
    }
  }

  Future<void> retry() => load();

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  void _handleAuthChanged() {
    if (!_authController.isAuthenticated) {
      _operationGeneration++;
      _requestInFlight = false;
      _completion = null;
      _loadedAccountId = null;
      _completedAccountId = null;
      _errorMessage = null;
      _status = OnboardingStatus.idle;
      notifyListeners();
      return;
    }
    if (_accountId != _loadedAccountId) {
      _operationGeneration++;
      _requestInFlight = false;
      _completion = null;
    }
    if (_accountId != _loadedAccountId ||
        _status == OnboardingStatus.idle ||
        _status == OnboardingStatus.error) {
      unawaited(load());
    }
  }

  String? get _accountId {
    final session = _authController.session;
    return session?.user?.id ?? session?.email ?? session?.phone;
  }

  bool _isCurrentOperation(int generation, String? accountId) =>
      generation == _operationGeneration &&
      _authController.isAuthenticated &&
      _accountId == accountId;

  @override
  void dispose() {
    _authController.removeListener(_handleAuthChanged);
    super.dispose();
  }
}
