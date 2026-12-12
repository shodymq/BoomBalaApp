import 'package:flutter/foundation.dart';

import '../../domain/account_security.dart';

enum SecuritySection { idle, loading, ready, error, unavailable }

/// 404 / feature_unavailable: the server does not offer the function.
bool _isUnavailable(AccountSecurityException e) =>
    e.statusCode == 404 ||
    e.code == 'feature_unavailable' ||
    e.code == 'capability_unavailable';

/// State of the Account Security Center: `/me/security` and `/me/sessions`
/// load independently, so a failing sessions list never hides the rest.
class SecurityCenterController extends ChangeNotifier {
  SecurityCenterController({
    required AccountSecurityRepository repository,
    required Future<void> Function() endLocalSession,
  })  : _repository = repository,
        _endLocalSession = endLocalSession;

  final AccountSecurityRepository _repository;

  /// Clears the local sign-in after the server revoked THIS session.
  final Future<void> Function() _endLocalSession;

  SecuritySection _securityState = SecuritySection.idle;
  SecuritySection _sessionsState = SecuritySection.idle;
  AccountSecuritySnapshot? _snapshot;
  List<DeviceSession> _sessions = const [];
  String? _securityError;
  String? _sessionsError;
  String? _actionError;
  bool _acting = false;
  int? _lastRevokedCount;
  bool _disposed = false;

  SecuritySection get securityState => _securityState;
  SecuritySection get sessionsState => _sessionsState;
  AccountSecuritySnapshot? get snapshot => _snapshot;
  List<DeviceSession> get sessions => _sessions;
  String? get securityError => _securityError;
  String? get sessionsError => _sessionsError;
  String? get actionError => _actionError;
  bool get acting => _acting;
  int? get lastRevokedCount => _lastRevokedCount;

  Future<void> load() async {
    if (_securityState == SecuritySection.loading) return;
    await Future.wait([_loadSecurity(), loadSessions()]);
  }

  Future<void> _loadSecurity() async {
    _securityState = SecuritySection.loading;
    _securityError = null;
    _notify();
    try {
      _snapshot = await _repository.loadSecurity();
      _securityState = SecuritySection.ready;
    } on AccountSecurityException catch (e) {
      _securityState = _isUnavailable(e)
          ? SecuritySection.unavailable
          : SecuritySection.error;
      _securityError = e.code;
    } catch (_) {
      _securityState = SecuritySection.error;
      _securityError = 'network';
    }
    _notify();
  }

  Future<void> loadSessions() async {
    if (_sessionsState == SecuritySection.loading) return;
    _sessionsState = SecuritySection.loading;
    _sessionsError = null;
    _notify();
    try {
      final list = await _repository.listSessions();
      _sessions = _sorted(list);
      _sessionsState = SecuritySection.ready;
    } on AccountSecurityException catch (e) {
      _sessionsState = _isUnavailable(e)
          ? SecuritySection.unavailable
          : SecuritySection.error;
      _sessionsError = e.code;
    } catch (_) {
      _sessionsState = SecuritySection.error;
      _sessionsError = 'network';
    }
    _notify();
  }

  static List<DeviceSession> _sorted(List<DeviceSession> list) {
    final copy = [...list];
    copy.sort((a, b) {
      if (a.isCurrent != b.isCurrent) return a.isCurrent ? -1 : 1;
      final x = a.lastUsedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final y = b.lastUsedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return y.compareTo(x);
    });
    return copy;
  }

  /// Revokes one session after the UI confirmed. Revoking the CURRENT one ends
  /// the local session (back to the Gateway).
  Future<bool> revokeSession(DeviceSession session) async {
    if (_acting) return false;
    _acting = true;
    _actionError = null;
    _notify();
    try {
      await _repository.revokeSession(session.id);
      _acting = false;
      if (session.isCurrent) {
        _notify();
        await _endLocalSession();
        return true;
      }
      _sessions = _sessions.where((s) => s.id != session.id).toList();
      _notify();
      return true;
    } on AccountSecurityException catch (e) {
      _acting = false;
      if (e.code == 'session_not_found') {
        // Already gone (revoked elsewhere): the goal is reached. Refresh.
        _sessions = _sessions.where((x) => x.id != session.id).toList();
        _notify();
        await loadSessions();
        return true;
      }
      _actionError = e.code;
      _notify();
      return false;
    } catch (_) {
      _acting = false;
      _actionError = 'network';
      _notify();
      return false;
    }
  }

  /// Signs out every other device. Exactly one of [proof] / [clerkSessionToken].
  Future<bool> revokeOthers({
    ReauthProof? proof,
    String? clerkSessionToken,
  }) async {
    if (_acting) return false;
    _acting = true;
    _actionError = null;
    _notify();
    try {
      _lastRevokedCount = await _repository.revokeOtherSessions(
        proof: proof,
        clerkSessionToken: clerkSessionToken,
      );
      _acting = false;
      _sessions = _sessions.where((s) => s.isCurrent).toList();
      _notify();
      return true;
    } on AccountSecurityException catch (e) {
      _acting = false;
      _actionError = e.code;
      _notify();
      return false;
    } catch (_) {
      _acting = false;
      _actionError = 'network';
      _notify();
      return false;
    }
  }

  void clearActionError() {
    if (_actionError == null) return;
    _actionError = null;
    _notify();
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
