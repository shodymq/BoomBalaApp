import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/payments/mobile_payment_gate.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/passes/data/api_pass_repository.dart';
import 'package:star_kids_mobile/features/tickets/data/api_ticket_purchase_repository.dart';

/// Session storage that fails loudly: a payment call that reached for the session would show up as an exception.
class _NoSession implements MobileAuthSessionStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw StateError('payment call reached storage: ${invocation.memberName}');
}

void main() {
  HttpServer? server;
  var requests = 0;

  setUpAll(() {
    HttpOverrides.global = null;
  });

  setUp(() async {
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server!.listen((request) async {
      requests += 1;
      request.response.statusCode = 500;
      await request.response.close();
    });
  });

  tearDown(() async {
    await server?.close(force: true);
    server = null;
  });

  ApiClient client() => ApiClient(baseUrl: 'http://127.0.0.1:${server!.port}/api/v1/mobile');

  test('online payments are off in this build and the gate reports it', () {
    expect(AppEnvironment.onlinePaymentsEnabled, isFalse);
    expect(MobilePaymentGate.checkoutAvailable, isFalse);
  });

  test('ticket checkout quote is refused before any request is sent', () async {
    final repo = ApiTicketPurchaseRepository(apiClient: client(), sessionStorage: _NoSession());
    final result = await repo.getCheckoutQuote(
      items: const [],
      visitDate: DateTime(2099, 5, 10),
      requestedBonusAmount: 0,
    );
    expect(result, isA<Failure>());
    expect((result as Failure).message, MobilePaymentGate.disabledMessage);
    expect(requests, 0);
  });

  test('ticket payment start is refused before any request is sent', () async {
    final repo = ApiTicketPurchaseRepository(apiClient: client(), sessionStorage: _NoSession());
    final result = await repo.startFreedomPayment(
      items: const [],
      visitDate: DateTime(2099, 5, 10),
      idempotencyKey: 'payment-key-0001',
      requestedBonusAmount: 0,
    );
    expect(result, isA<Failure>());
    expect(requests, 0);
  });

  test('pass quote is refused before any request is sent', () async {
    final repo = ApiPassRepository(apiClient: client(), sessionStorage: _NoSession());
    final result = await repo.quote(childId: 'child-1', passPlanId: 'plan-1', branchId: 'branch-main');
    expect(result, isA<Failure>());
    expect((result as Failure).message, MobilePaymentGate.disabledMessage);
    expect(requests, 0);
  });

  test('pass payment start is refused before any request is sent', () async {
    final repo = ApiPassRepository(apiClient: client(), sessionStorage: _NoSession());
    final result = await repo.startPayment(
      childId: 'child-1',
      passPlanId: 'plan-1',
      branchId: 'branch-main',
      idempotencyKey: 'pass-key-0001',
    );
    expect(result, isA<Failure>());
    expect(requests, 0);
  });
}
