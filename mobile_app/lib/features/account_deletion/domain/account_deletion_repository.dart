/// Why the server refused to erase the account right now.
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
  const AccountDeletionOutcome({required this.identityDeletionPending});

  /// The data is erased; removal of the sign-in identity at the provider is
  /// still being retried by the server.
  final bool identityDeletionPending;
}

abstract interface class AccountDeletionRepository {
  /// Erases the signed-in account. [clerkSessionToken] must come from a NEW
  /// sign-in performed for this request (re-confirmation of identity).
  Future<AccountDeletionOutcome> deleteAccount(String clerkSessionToken);
}
