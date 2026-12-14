import 'dart:async';

import 'package:flutter/foundation.dart';

import '../features/children/presentation/controllers/children_controller.dart';
import '../features/loyalty/presentation/controllers/loyalty_controller.dart';
import '../features/profile/presentation/controllers/profile_controller.dart';

typedef AccountIdentityReader = String? Function();

/// Invalidates shared family state whenever the authenticated account changes.
///
/// This small lifecycle helper deliberately owns no app state of its own. It
/// only observes the existing auth notifier and delegates the reset to the
/// account-scoped controllers, keeping logout/account-switch cleanup out of
/// individual pages.
class AccountStateCoordinator {
  AccountStateCoordinator({
    required Listenable authListenable,
    required AccountIdentityReader readIdentity,
    required ProfileController profileController,
    required ChildrenController childrenController,
    LoyaltyController? loyaltyController,
    Future<void> Function()? clearAccountStorage,
  })  : _authListenable = authListenable,
        _loyaltyController = loyaltyController,
        _clearAccountStorage = clearAccountStorage,
        _readIdentity = readIdentity,
        _profileController = profileController,
        _childrenController = childrenController,
        _lastIdentity = readIdentity() {
    _authListenable.addListener(_handleAuthChanged);
  }

  final Listenable _authListenable;
  final AccountIdentityReader _readIdentity;
  final ProfileController _profileController;
  final ChildrenController _childrenController;
  final LoyaltyController? _loyaltyController;
  final Future<void> Function()? _clearAccountStorage;
  String? _lastIdentity;

  void _handleAuthChanged() {
    final nextIdentity = _readIdentity();
    if (nextIdentity == _lastIdentity) {
      return;
    }

    final previousIdentity = _lastIdentity;
    _lastIdentity = nextIdentity;
    _profileController.resetForAccountChange();
    _childrenController.resetForAccountChange();
    _loyaltyController?.resetForAccountChange();
    // Only when leaving a known account (logout or switch). A cold start
    // restoring the same account goes null -> account and must keep the
    // offline ticket/pass QR cache.
    final clearStorage = _clearAccountStorage;
    if (clearStorage != null && previousIdentity != null) {
      unawaited(
        clearStorage().catchError((Object _) {
          // Best effort: a storage failure must not block sign-out.
        }),
      );
    }
  }

  void dispose() {
    _authListenable.removeListener(_handleAuthChanged);
  }
}
