import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/account_deletion/data/api_account_deletion_repository.dart';
import 'package:star_kids_mobile/features/account_deletion/domain/account_deletion_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';

ReauthProof _proof(ReauthPurpose p, {int minutes = 5}) => ReauthProof(
    value: 'del-proof',
    purpose: p,
    expiresAt: DateTime.now().add(Duration(minutes: minutes)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<(ApiAccountDeletionRepository, List<http.Request>)> make(
      http.Response Function() answer) async {
    final storage = MobileAuthSessionStorage();
    await storage.saveSession(MobileAuthSession(
      user: const MobileAuthUser(id: 'u1'),
      accessToken: 'a',
      refreshToken: 'r',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    ));
    final requests = <http.Request>[];
    final repo = ApiAccountDeletionRepository(
      apiClient: ApiClient(
        baseUrl: 'http://test.invalid/api/v1/mobile',
        httpClient: MockClient((r) async {
          requests.add(r);
          return answer();
        }),
      ),
      sessionStorage: storage,
      onDeleted: () async {},
    );
    return (repo, requests);
  }

  http.Response json(int s, Object b) => http.Response(jsonEncode(b), s,
      headers: {'content-type': 'application/json'});

  test('third branch sends ONLY passwordReauthProof + confirmation', () async {
    final (repo, requests) = await make(() => json(200, {
          'status': 'deleted',
          'identityDeletion': 'none',
          'blockers': [],
          'appleRevocation': 'not_applicable',
        }));
    final outcome = await repo
        .deleteAccountWithPassword(_proof(ReauthPurpose.accountDeletion));
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(
        body, {'passwordReauthProof': 'del-proof', 'confirmation': 'DELETE'});
    expect(requests.single.url.path, endsWith('/me/account-deletion'));
    expect(outcome.scheduled, isFalse);
  });

  test('scheduled outcome and blockers keep their meaning', () async {
    final (repo, _) = await make(() => json(200, {
          'status': 'scheduled',
          'identityDeletion': 'pending',
          'blockers': ['valid_ticket'],
        }));
    final o = await repo
        .deleteAccountWithPassword(_proof(ReauthPurpose.accountDeletion));
    expect(o.scheduled, isTrue);
    expect(o.blockers, [AccountDeletionBlocker.validTicket]);
  });

  test('a wrong-purpose or expired proof is refused locally (no request)',
      () async {
    final (repo, requests) = await make(() => json(200, {}));
    for (final p in [
      _proof(ReauthPurpose.phoneChange),
      _proof(ReauthPurpose.accountDeletion, minutes: -1),
    ]) {
      await expectLater(
          repo.deleteAccountWithPassword(p),
          throwsA(isA<AccountDeletionException>()
              .having((e) => e.reauthenticationFailed, 'reauth', isTrue)));
    }
    expect(requests, isEmpty);
  });

  test('server-side proof rejection asks for the password again', () async {
    for (final (status, code) in [
      (401, 'invalid_or_expired_proof'),
      (403, 'reauth_required'),
    ]) {
      final (repo, _) = await make(() => json(status, {
            'error': {'code': code}
          }));
      await expectLater(
          repo.deleteAccountWithPassword(_proof(ReauthPurpose.accountDeletion)),
          throwsA(isA<AccountDeletionException>()
              .having((e) => e.reauthenticationFailed, 'reauth', isTrue)));
    }
  });

  test('existing blocked/pending contracts are unchanged for this branch',
      () async {
    final (repo, _) = await make(() => json(409, {
          'error': {
            'code': 'account_deletion_blocked',
            'details': [
              {'field': 'active_pass'}
            ]
          }
        }));
    await expectLater(
        repo.deleteAccountWithPassword(_proof(ReauthPurpose.accountDeletion)),
        throwsA(isA<AccountDeletionException>().having((e) => e.blockers,
            'blockers', [AccountDeletionBlocker.activePass])));
  });
}
