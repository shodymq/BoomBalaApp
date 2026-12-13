import '../../../core/api/api_client.dart';
import '../../auth/data/mobile_auth_authorization.dart';
import '../../auth/data/mobile_auth_session_storage.dart';
import '../../security/domain/account_security.dart';
import '../domain/account_deletion_repository.dart';

class ApiAccountDeletionRepository implements AccountDeletionRepository {
  ApiAccountDeletionRepository({
    required ApiClient apiClient,
    required MobileAuthSessionStorage sessionStorage,
    required Future<void> Function() onDeleted,
  })  : _apiClient = apiClient,
        _sessionStorage = sessionStorage,
        _onDeleted = onDeleted;

  final ApiClient _apiClient;
  final MobileAuthSessionStorage _sessionStorage;

  /// Clears local state after the server confirmed the erasure.
  final Future<void> Function() _onDeleted;

  @override
  Future<AccountDeletionOutcome> deleteAccount(
    String clerkSessionToken, {
    String? appleAuthorizationCode,
  }) {
    // The real confirmation is the fresh provider sign-in; the typed word
    // exists for API clients and is supplied by the app.
    return _delete({
      'clerkSessionToken': clerkSessionToken,
      if (appleAuthorizationCode != null && appleAuthorizationCode.isNotEmpty)
        'appleAuthorizationCode': appleAuthorizationCode,
    });
  }

  @override
  Future<AccountDeletionOutcome> deleteAccountWithPhoneCode({
    required String verificationId,
    required String code,
  }) {
    return _delete({'phoneVerificationId': verificationId, 'phoneCode': code});
  }

  @override
  Future<AccountDeletionOutcome> deleteAccountWithPassword(
      ReauthProof proof) async {
    final String value;
    try {
      value = proof.consume(ReauthPurpose.accountDeletion, DateTime.now());
    } on AccountSecurityException {
      throw const AccountDeletionException(
        'Подтвердите пароль ещё раз.',
        reauthenticationFailed: true,
      );
    }
    return await _delete({'passwordReauthProof': value});
  }

  Future<AccountDeletionOutcome> _delete(Map<String, dynamic> proof) async {
    final session = await _sessionStorage.readFreshSession();
    if (session == null) {
      throw const AccountDeletionException('Войдите в аккаунт и повторите.');
    }
    final ApiClientResponse response;
    try {
      response = await _apiClient.postJson(
        '/me/account-deletion',
        body: {
          ...proof,
          'confirmation': 'DELETE',
        },
        headers: buildMobileAuthAuthorizationHeader(session),
      );
    } catch (_) {
      throw const AccountDeletionException(
        'Не удалось связаться с сервером. Проверьте интернет и повторите.',
      );
    }

    if (response.isSuccess) {
      final body = response.jsonBody;
      final scheduled = body?['status'] == 'scheduled';
      final pending = body?['identityDeletion'] == 'pending';
      // Local sign-in is cleared by completeLocalCleanup() when the user
      // leaves the result screen. Scheduled: it is never cleared, so the
      // customer keeps using what they paid for.
      return AccountDeletionOutcome(
        identityDeletionPending: pending,
        scheduled: scheduled,
        blockers: _blockerNames(body?['blockers']),
        appleRevocationUnconfirmed: body?['appleRevocation'] == 'not_confirmed',
      );
    }

    final error = _error(response);
    final code = error?['code'] as String?;
    if (code == 'invalid_or_expired_proof' || code == 'reauth_required') {
      throw const AccountDeletionException(
        'Подтвердите пароль ещё раз.',
        reauthenticationFailed: true,
      );
    }
    switch (response.statusCode) {
      case 401:
        throw const AccountDeletionException(
          'Сессия недействительна. Войдите в аккаунт и повторите.',
        );
      case 403:
        throw const AccountDeletionException(
          'Не удалось подтвердить личность. Войдите через тот же аккаунт и повторите.',
          reauthenticationFailed: true,
        );
      case 409:
        if (code == 'account_deletion_blocked') {
          throw AccountDeletionException(
            'Сейчас аккаунт удалить нельзя.',
            blockers: _blockers(error),
          );
        }
        if (code == 'account_deletion_pending') {
          throw const AccountDeletionException(
            'Удаление аккаунта уже запрошено.',
          );
        }
        throw const AccountDeletionException(
          'Этот аккаунт нельзя удалить из приложения. Обратитесь в центр.',
        );
      default:
        throw const AccountDeletionException(
          'Не удалось удалить аккаунт. Попробуйте позже.',
        );
    }
  }

  @override
  Future<void> completeLocalCleanup() => _onDeleted();

  Map<String, dynamic>? _error(ApiClientResponse response) {
    final body = response.jsonBody;
    final error = body?['error'];
    return error is Map<String, dynamic> ? error : null;
  }

  List<AccountDeletionBlocker> _blockers(Map<String, dynamic>? error) {
    final details = error?['details'];
    if (details is! List) return const [];
    return _blockerNames([
      for (final d in details)
        if (d is Map<String, dynamic>) d['field'],
    ]);
  }

  List<AccountDeletionBlocker> _blockerNames(Object? names) {
    if (names is! List) return const [];
    const map = {
      'valid_ticket': AccountDeletionBlocker.validTicket,
      'active_pass': AccountDeletionBlocker.activePass,
      'payment_in_progress': AccountDeletionBlocker.paymentInProgress,
      'visit_in_progress': AccountDeletionBlocker.visitInProgress,
      'confirmed_birthday': AccountDeletionBlocker.confirmedBirthday,
    };
    return [
      for (final n in names)
        if (map.containsKey(n)) map[n]!,
    ];
  }
}
