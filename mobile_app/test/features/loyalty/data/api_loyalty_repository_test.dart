import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/loyalty/data/api_loyalty_repository.dart';
import 'package:star_kids_mobile/features/loyalty/domain/loyalty_account.dart';
import 'package:star_kids_mobile/features/loyalty/domain/loyalty_transaction.dart';

/// Staging regression: /loyalty/account and /loyalty/transactions returned
/// 404 at the ingress. That must stay a failure, never an empty balance or an
/// empty history. A real zero balance / no history is a 200.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ApiLoyaltyRepository> repositoryWith(
    Future<http.Response> Function(http.Request request) handler,
  ) async {
    final storage = MobileAuthSessionStorage();
    await storage.saveSession(
      MobileAuthSession(
        user: const MobileAuthUser(id: 'user-1', phone: '+77071234567'),
        phone: '+77071234567',
        accessToken: 'access',
        refreshToken: 'refresh',
        tokenType: 'bearer',
        verifiedAt: DateTime.parse('2026-12-01T00:00:00Z'),
      ),
    );
    return ApiLoyaltyRepository(
      apiClient: ApiClient(
        baseUrl: 'http://example.com',
        httpClient: MockClient(handler),
      ),
      sessionStorage: storage,
    );
  }

  http.Response json(Object body, int status) => http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json'},
      );

  test('account 200 with zero balance is success (no accrual yet)', () async {
    final repository = await repositoryWith(
      (_) async => json({'balance': 0, 'availableBalance': 0}, 200),
    );

    final result = await repository.fetchAccount();

    expect(result, isA<Success<LoyaltyAccount>>());
    expect((result as Success<LoyaltyAccount>).data.balance, 0);
  });

  test('account 404 is a failure, not a zero balance', () async {
    final repository = await repositoryWith(
      (_) async => http.Response('<html>404</html>', 404),
    );

    expect(await repository.fetchAccount(), isA<Failure<LoyaltyAccount>>());
  });

  test('transactions 200 with no items is an empty success', () async {
    final repository =
        await repositoryWith((_) async => json({'items': <Object>[]}, 200));

    final result = await repository.fetchTransactions();

    expect(result, isA<Success<List<LoyaltyTransaction>>>());
    expect((result as Success<List<LoyaltyTransaction>>).data, isEmpty);
  });

  test('transactions 404 / 500 are failures, not empty history', () async {
    for (final status in [404, 500]) {
      final repository =
          await repositoryWith((_) async => http.Response('', status));
      expect(
        await repository.fetchTransactions(),
        isA<Failure<List<LoyaltyTransaction>>>(),
        reason: 'status $status',
      );
    }
  });
}
