// Release V1 runs WITHOUT online payments. With the flag off the app must
// show no buy/pay/checkout entry point and must never touch a payment path.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/passes/domain/pass.dart';
import 'package:star_kids_mobile/features/passes/domain/pass_repository.dart';
import 'package:star_kids_mobile/features/prices_rules/domain/branch_prices_rules.dart';
import 'package:star_kids_mobile/features/prices_rules/domain/prices_rules_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/branch_ticket_config.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/ticket_config_repository.dart';
import 'package:star_kids_mobile/features/tickets/presentation/models/tickets_page_args.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';
import 'package:star_kids_mobile/features/tickets/presentation/sheets/ticket_prices_sheet.dart';
import 'package:star_kids_mobile/features/tickets/presentation/ticket_sales.dart';

import '../../helpers/test_app_harness.dart';

class _NoTickets implements IssuedTicketRepository {
  @override
  Future<List<IssuedTicket>> listIssuedTickets() async => const [];
  @override
  Future<IssuedTicket> getIssuedTicket(String ticketId) =>
      throw UnimplementedError();
  @override
  Future<String> getIssuedTicketQrPayload(String ticketId) =>
      throw UnimplementedError();
}

/// Any payment-related call fails the test.
class _Passes implements PassRepository {
  var paymentCalls = 0;
  @override
  Future<Result<List<PassPlan>>> listPlans({String? branchId}) async =>
      const Success<List<PassPlan>>([]);
  @override
  Future<Result<List<CustomerPass>>> listPasses() async =>
      const Success<List<CustomerPass>>([]);
  @override
  Future<Result<CustomerPass>> getPass(String passId) =>
      throw UnimplementedError();
  @override
  Future<Result<String>> getPassQrPayload(String passId) =>
      throw UnimplementedError();
  @override
  Future<Result<PassQuote>> quote({
    required String childId,
    required String passPlanId,
    required String branchId,
  }) {
    paymentCalls++;
    throw UnimplementedError();
  }

  @override
  Future<Result<PassPaymentStart>> startPayment({
    required String childId,
    required String passPlanId,
    required String branchId,
    required String idempotencyKey,
  }) {
    paymentCalls++;
    throw UnimplementedError();
  }
}

class _Rules implements PricesRulesRepository {
  @override
  Future<BranchPricesRules> getForBranch(String branchId) async =>
      const BranchPricesRules(
        branchId: 'b',
        introTitle: '',
        introDescription: '',
        visitTariffs: [],
        rules: ['Дети до 12 лет только с взрослыми'],
        birthdayNote: '',
      );
}

class _Prices implements TicketConfigRepository {
  @override
  Future<BranchTicketConfig> getForBranch(String branchId) async =>
      const BranchTicketConfig(
        branchId: 'b',
        items: [
          TicketConfigItem(
            id: 't1',
            title: 'Детский билет',
            priceTenge: 3700,
            description: 'Вход для ребёнка',
            badgeLabels: [],
          ),
        ],
        notes: ['Взрослые бесплатно'],
      );
}

const _buyWords = [
  'Купить билет',
  'Купить ещё билет',
  'Купить абонемент',
  'Купить',
  'Оплатить',
  'Билет сатып алу',
  'Абонемент сатып алу',
];

void main() {
  setUp(() {
    AppEnvironment.onlinePaymentsTestOverride = false;
    AppEnvironment.familyTestOverride = true;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => AppEnvironment.onlinePaymentsTestOverride = null);

  test('payments are off by default in V1', () {
    AppEnvironment.onlinePaymentsTestOverride = null;
    expect(AppEnvironment.onlinePaymentsEnabled, isFalse);
  });

  testWidgets('empty tickets: no buy/pay button, info only', (tester) async {
    await tester.pumpWidget(buildTestApp(
      child: TicketsPage(repository: _NoTickets(), passRepository: _Passes()),
    ));
    await tester.pumpAndSettle();
    for (final w in _buyWords) {
      expect(find.text(w), findsNothing, reason: w);
    }
    expect(find.textContaining('на кассе центра'), findsOneWidget);
  });

  testWidgets('passes tab: no buy/pay button and no payment call',
      (tester) async {
    final passes = _Passes();
    await tester.pumpWidget(buildTestApp(
      child: TicketsPage(
        repository: _NoTickets(),
        passRepository: passes,
        initialSection: TicketsSection.passes,
      ),
    ));
    await tester.pumpAndSettle();
    for (final w in _buyWords) {
      expect(find.text(w), findsNothing, reason: w);
    }
    expect(passes.paymentCalls, 0);
  });

  testWidgets('"Prices and box office" shows real prices and cannot buy',
      (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(buildTestApp(
      child: Builder(builder: (c) {
        ctx = c;
        return const Scaffold(body: SizedBox());
      }),
    ));
    expect(TicketSales.online, isFalse);
    expect(TicketSales.ctaLabel(ctx), 'Цены и касса');
    unawaited(showTicketPricesSheet(ctx,
        repository: _Prices(), rulesRepository: _Rules()));
    await tester.pumpAndSettle();
    expect(find.text('Детский билет'), findsOneWidget);
    expect(find.text('3700 ₸'), findsOneWidget);
    expect(find.text('Взрослые бесплатно'), findsOneWidget);
    expect(find.textContaining('Дети до 12 лет'), findsOneWidget);
    expect(
        find.textContaining('Онлайн-оплата пока недоступна'), findsOneWidget);
    for (final w in _buyWords) {
      expect(find.text(w), findsNothing, reason: w);
    }
  });

  testWidgets('TicketSales.open never reports a completed purchase',
      (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(buildTestApp(
      child: Builder(builder: (c) {
        ctx = c;
        return const Scaffold(body: SizedBox());
      }),
    ));
    final f = TicketSales.open(ctx);
    await tester.pump();
    Navigator.of(ctx).pop();
    await tester.pumpAndSettle();
    expect(await f, isFalse);
  });
}

void unawaited(Future<void> f) {}
