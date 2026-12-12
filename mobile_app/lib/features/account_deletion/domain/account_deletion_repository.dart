import '../../security/domain/account_security.dart';

/// Obligations that postpone the erasure of the account.
enum AccountDeletionBlocker {
  validTicket,
  activePass,
  paymentInProgress,
  visitInProgress,
  confirmedBirthday,
}

class AccountDeletionException implements Exception {
  const AccountDeletionException(
    this.message, {
    this.blockers = const [],
    this.reauthenticationFailed = false,
  });

  final String message;
  final List<AccountDeletionBlocker> blockers;

  /// The fresh provider sign-in was rejected (stale, wrong account).
  final bool reauthenticationFailed;

  @override
  String toString() => 'AccountDeletionException: $message';
}

class AccountDeletionOutcome {
  const AccountDeletionOutcome({
    required this.identityDeletionPending,
    this.scheduled = false,
    this.blockers = const [],
    this.appleRevocationUnconfirmed = false,
  });

  /// Obligations (valid ticket/pass, ...) are still open: nothing is erased
  /// yet, the account stays usable for them and is erased automatically when
  /// they end. The user stays signed in.
  final bool scheduled;
  final List<AccountDeletionBlocker> blockers;

  /// The user had Sign in with Apple and the server could not confirm that
  /// Apple's grant was revoked; they can remove it in Apple ID settings.
  final bool appleRevocationUnconfirmed;

  /// The data is erased; removal of the sign-in identity at the provider is
  /// still being retried by the server.
  final bool identityDeletionPending;
}

abstract interface class AccountDeletionRepository {
  /// Erases the signed-in account. [clerkSessionToken] must come from a NEW
  /// sign-in performed for this request (re-confirmation of identity).
  /// [appleAuthorizationCode]: from the same fresh Sign in with Apple, so the
  /// server can revoke the Apple grant.
  Future<AccountDeletionOutcome> deleteAccount(
    String clerkSessionToken, {
    String? appleAuthorizationCode,
  });

  /// Same erasure, re-confirmed with a fresh WhatsApp code that the server sent
  /// to the account's own verified phone for this purpose.
  Future<AccountDeletionOutcome> deleteAccountWithPhoneCode({
    required String verificationId,
    required String code,
  });

  /// Third, mutually exclusive branch (Auth V2): re-confirmed with a fresh
  /// one-time password proof (purpose `account_deletion`). Works for an
  /// account whose phone was never verified.
  Future<AccountDeletionOutcome> deleteAccountWithPassword(ReauthProof proof);

  /// Drops the (already server-revoked) local sign-in. Called only when the
  /// user leaves the confirmation screen: clearing it earlier would flip the
  /// app to the login gate and tear the screen down before the user could read
  /// the outcome (e.g. the Apple revocation steps).
  Future<void> completeLocalCleanup();
}
