import 'dart:convert';

import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/prices_rules/data/api_prices_rules_repository.dart';
import 'package:star_kids_mobile/features/prices_rules/domain/branch_prices_rules.dart';
import 'package:star_kids_mobile/features/prices_rules/domain/prices_rules_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _CountingFallback implements PricesRulesRepository {
  _CountingFallback({this.error});

  final Object? error;
  int calls = 0;

  @override
  Future<BranchPricesRules> getForBranch(String branchId) async {
    calls++;
    if (error != null) throw error!;
    return BranchPricesRules(
      branchId: branchId,
      introTitle: 'fallback',
      introDescription: '',
      visitTariffs: const [],
      rules: const [],
      birthdayNote: '',
      disclaimer: null,
      menuSections: const [],
      birthdayPackages: const [],
    );
  }
}

ApiPricesRulesRepository _repo(
  http.Client client,
  PricesRulesRepository fallback,
) =>
    ApiPricesRulesRepository(
      apiClient: ApiClient(baseUrl: 'http://test', httpClient: client),
      fallbackRepository: fallback,
    );

void main() {
  test('successful response is mapped and fallback is not called', () async {
    final client = MockClient((_) async => http.Response(
          jsonEncode({
            'branch_id': 'b1',
            'intro_title': 'remote',
            'intro_description': '',
            'birthday_note': '',
            'visit_tariffs': <dynamic>[],
            'rules': <dynamic>[],
          }),
          200,
          headers: {'content-type': 'application/json'},
        ));
    final fallback = _CountingFallback();

    final result = await _repo(client, fallback).getForBranch('b1');

    expect(result.introTitle, 'remote');
    expect(fallback.calls, 0);
  });

  test('non-success response falls back exactly once', () async {
    final client = MockClient((_) async => http.Response('{}', 500));
    final fallback = _CountingFallback();

    final result = await _repo(client, fallback).getForBranch('b1');

    expect(result.introTitle, 'fallback');
    expect(fallback.calls, 1);
  });

  test('transport error falls back exactly once', () async {
    final client =
        MockClient((_) async => throw http.ClientException('network down'));
    final fallback = _CountingFallback();

    final result = await _repo(client, fallback).getForBranch('b1');

    expect(result.introTitle, 'fallback');
    expect(fallback.calls, 1);
  });

  test('fallback error propagates once without a second fallback call',
      () async {
    final client = MockClient((_) async => http.Response('{}', 500));
    final fallback = _CountingFallback(error: StateError('fallback down'));

    await expectLater(
      _repo(client, fallback).getForBranch('b1'),
      throwsA(isA<StateError>()),
    );
    expect(fallback.calls, 1);
  });

  group('store build (no development fixtures)', () {
    setUp(() => AppEnvironment.fixturesTestOverride = false);
    tearDown(() => AppEnvironment.fixturesTestOverride = null);

    for (final status in [404, 500, 503]) {
      test('HTTP $status never yields seed or invented prices', () async {
        final fallback = _CountingFallback();
        final client = MockClient((_) async => http.Response(
              jsonEncode({
                'error': {'code': 'not_found'}
              }),
              status,
              headers: {'content-type': 'application/json'},
            ));

        await expectLater(
          _repo(client, fallback).getForBranch('b1'),
          throwsA(isA<StateError>()),
        );
        expect(fallback.calls, 0,
            reason: 'seed data must not be used in a store build');
      });
    }

    test('network failure never yields seed prices', () async {
      final fallback = _CountingFallback();
      final client =
          MockClient((_) async => throw http.ClientException('offline'));

      await expectLater(
        _repo(client, fallback).getForBranch('b1'),
        throwsA(isA<StateError>()),
      );
      expect(fallback.calls, 0);
    });
  });
}
