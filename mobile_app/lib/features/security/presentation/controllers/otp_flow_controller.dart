import 'package:flutter/foundation.dart';

import '../../domain/account_security.dart';

enum OtpFlowStatus { idle, requesting, awaitingCode, verifying, done }

/// One OTP-confirmed operation: request a challenge, enter a 6-digit code,
/// complete. Generic so verification, claim, phone change, recovery-code
/// rotation and password recovery share the same safe behaviour:
///
/// * a request is only ever sent by an explicit call (never on construction);
/// * the resend cooldown is the SERVER's `resendAfterSeconds`;
/// * a wrong code does NOT burn the challenge: the user stays on the code step;
/// * an undetermined outcome (lost response) is never retried automatically;
/// * a double tap sends one request.
class OtpFlowController<T> extends ChangeNotifier {
  OtpFlowController({
    required Future<V2OtpChallenge> Function() request,
    required Future<T> Function(String challengeId, String code) complete,
    DateTime Function()? now,
  })  : _request = request,
        _complete = complete,
        _now = now ?? DateTime.now;

  final Future<V2OtpChallenge> Function() _request;
  final Future<T> Function(String challengeId, String code) _complete;
  final DateTime Function() _now;

  OtpFlowStatus _status = OtpFlowStatus.idle;
  V2OtpChallenge? _challenge;
  AccountSecurityException? _error;
  DateTime? _blockedUntil;
  T? _result;
  bool _disposed = false;

  OtpFlowStatus get status => _status;
  AccountSecurityException? get error => _error;
  T? get result => _result;
  bool get busy =>
      _status == OtpFlowStatus.requesting || _status == OtpFlowStatus.verifying;

  /// True when the last completion had an unknown outcome: the code may have
  /// been used, so the UI says so and does not resubmit on its own.
  bool get outcomeUnknown => _error?.outcomeUnknown ?? false;

  bool get challengeExpired {
    final c = _challenge;
    return c != null && !_now().isBefore(c.expiresAt);
  }

  int get secondsUntilResend {
    var until = _blockedUntil;
    final c = _challenge;
    if (c?.resendAt != null && (until == null || c!.resendAt!.isAfter(until))) {
      until = c!.resendAt;
    }
    if (until == null) return 0;
    final left = until.difference(_now()).inSeconds + 1;
    return left > 0 ? left : 0;
  }

  bool get canRequest => !busy && secondsUntilResend == 0;

  /// First request or an explicit resend. Returns true when a challenge exists.
  Future<bool> requestCode() async {
    if (busy || _status == OtpFlowStatus.done) return false;
    if (secondsUntilResend > 0) return false;
    _status = OtpFlowStatus.requesting;
    _error = null;
    _notify();
    try {
      _challenge = await _request();
      _status = OtpFlowStatus.awaitingCode;
      _notify();
      return true;
    } on AccountSecurityException catch (e) {
      _fail(e, keepChallenge: false);
      return false;
    } catch (_) {
      _fail(
        const AccountSecurityException('network', outcomeUnknown: true),
        keepChallenge: false,
      );
      return false;
    }
  }

  /// [code] must be exactly six ASCII digits; anything else never leaves the
  /// device.
  Future<bool> submitCode(String code) async {
    final c = _challenge;
    if (busy || c == null || _status != OtpFlowStatus.awaitingCode) {
      return false;
    }
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      _error = const AccountSecurityException('validation_error');
      _notify();
      return false;
    }
    if (challengeExpired) {
      _error = const AccountSecurityException('challenge_expired');
      _notify();
      return false;
    }
    _status = OtpFlowStatus.verifying;
    _error = null;
    _notify();
    try {
      _result = await _complete(c.challengeId, code);
      _status = OtpFlowStatus.done;
      _notify();
      return true;
    } on AccountSecurityException catch (e) {
      _fail(e, keepChallenge: true);
      return false;
    } catch (_) {
      _fail(
        const AccountSecurityException('network', outcomeUnknown: true),
        keepChallenge: true,
      );
      return false;
    }
  }

  void _fail(AccountSecurityException e, {required bool keepChallenge}) {
    _error = e;
    final retry = e.retryAfterSeconds;
    if (e.code == 'rate_limited' && retry != null) {
      _blockedUntil = _now().add(Duration(seconds: retry));
    }
    _status = keepChallenge && _challenge != null
        ? OtpFlowStatus.awaitingCode
        : OtpFlowStatus.idle;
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
