import '../../../core/api/api_client.dart';
import '../../auth/data/mobile_auth_authorization.dart';
import '../../auth/data/mobile_auth_session_storage.dart';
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
  Future<AccountDeletionOutcome> deleteAccount(String clerkSessionToken) async {
    final session = await _sessionStorage.readFreshSession();
    if (session == null) {
      throw const AccountDeletionException('Войдите в аккаунт и повторите.');
    }
    final ApiClientResponse response;
    try {
      response = await _apiClient.postJson(
        '/me/account-deletion',
        body: {
          'clerkSessionToken': clerkSessionToken,
          // The real confirmation is the fresh provider sign-in; the typed
          // word exists for API clients and is supplied by the app.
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
      final pending = response.jsonBody?['identityDeletion'] == 'pending';
      await _onDeleted();
      return AccountDeletionOutcome(identityDeletionPending: pending);
    }

    final error = _error(response);
    final code = error?['code'] as String?;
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
        throw const AccountDeletionException(
          'Этот аккаунт нельзя удалить из приложения. Обратитесь в центр.',
        );
      default:
        throw const AccountDeletionException(
          'Не удалось удалить аккаунт. Попробуйте позже.',
        );
    }
  }

  Map<String, dynamic>? _error(ApiClientResponse response) {
    final body = response.jsonBody;
    final error = body?['error'];
    return error is Map<String, dynamic> ? error : null;
  }

  List<AccountDeletionBlocker> _blockers(Map<String, dynamic>? error) {
    final details = error?['details'];
    if (details is! List) return const [];
    const map = {
      'valid_ticket': AccountDeletionBlocker.validTicket,
      'active_pass': AccountDeletionBlocker.activePass,
      'payment_in_progress': AccountDeletionBlocker.paymentInProgress,
      'visit_in_progress': AccountDeletionBlocker.visitInProgress,
      'confirmed_birthday': AccountDeletionBlocker.confirmedBirthday,
    };
    return [
      for (final d in details)
        if (d is Map<String, dynamic> && map.containsKey(d['field']))
          map[d['field']]!,
    ];
  }
}
