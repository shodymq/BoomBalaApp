import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/widgets/star_kids_quick_actions_sheet.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/passes/domain/pass.dart';
import 'package:star_kids_mobile/features/passes/domain/pass_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';

import '../../helpers/test_app_harness.dart';

class _Tickets implements IssuedTicketRepository {
  @override
  Future<List<IssuedTicket>> listIssuedTickets() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Passes implements PassRepository {
  @override
  Future<Result<List<CustomerPass>>> listPasses() async => const Success(<CustomerPass>[]);

  @override
  Future<Result<List<PassPlan>>> listPlans({String? branchId}) async => const Success(<PassPlan>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

void main() {
  testWidgets('the quick actions sheet offers no ticket purchase while online payments are off', (tester) async {
    await tester.pumpWidget(buildTestApp(
      child: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showStarKidsQuickActionsSheet(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Мои билеты'), findsOneWidget, reason: 'the sheet opened');
    expect(find.text('Купить входной билет'), findsNothing);
  });

  testWidgets('an empty Tickets page offers no purchase and says where tickets are bought', (tester) async {
    await tester.pumpWidget(buildTestApp(
      child: TicketsPage(repository: _Tickets(), passRepository: _Passes()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Купить билет'), findsNothing);
    expect(find.text('Купить'), findsNothing);
    expect(find.text('Купить абонемент'), findsNothing);
    expect(find.text('Билеты приобретаются в центре Boom Bala.'), findsOneWidget);
  });
}
