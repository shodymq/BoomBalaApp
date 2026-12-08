import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';

IssuedTicket _ticket(String status) => IssuedTicket(
      ticketId: 't',
      ticketNumber: 'QA-1',
      ticketItemId: 'i',
      title: 'Билет',
      branchId: 'b',
      branchName: 'Филиал',
      visitDate: null,
      priceTenge: 0,
      status: status,
      issuedAt: DateTime(2026),
    );

void main() {
  test('known statuses get localized labels', () {
    expect(_ticket('issued').statusLabels.$1, 'Действует');
    expect(_ticket('used').statusLabels.$1, 'Использован');
    expect(_ticket('cancelled').statusLabels.$1, 'Отменён');
    expect(_ticket('refunded').statusLabels.$1, 'Возвращён');
  });

  test('unknown backend codes never leak to the UI', () {
    final labels = _ticket('some_new_code').statusLabels;
    expect(labels.$1, isNot(contains('some_new_code')));
    expect(labels.$2, isNot(contains('some_new_code')));
  });
}
