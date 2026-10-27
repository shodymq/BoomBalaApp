import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/requests/domain/request_status.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/v1/home/v1_home_model.dart';

final _today = DateTime(2099, 5, 10);

IssuedTicket _ticket({String status = 'issued', DateTime? visit}) => IssuedTicket(
      ticketId: 't1',
      ticketNumber: 'B-1',
      ticketItemId: 'i1',
      title: 'Входной билет',
      branchId: 'b1',
      branchName: 'Главный',
      visitDate: visit,
      priceTenge: 3000,
      status: status,
      issuedAt: DateTime(2099, 5, 1),
    );

RequestHistoryItem _req(RequestStatus status, {DateTime? date}) => RequestHistoryItem(
      id: 'r-${status.name}',
      type: RequestType.birthdayRequest,
      status: status,
      createdAt: DateTime(2099, 5, 2),
      requestedDate: date,
      childName: 'Алина',
    );

V1Block<T> ok<T>(T v) => V1Block<T>.loaded(v);
V1Block<T> bad<T>() => V1Block<T>.failed();

V1HomeSnapshot _snap({
  V1Block<List<IssuedTicket>>? tickets,
  V1Block<List<RequestHistoryItem>>? requests,
  V1Block<List<Child>>? children,
}) =>
    V1HomeSnapshot(
      tickets: tickets ?? ok(const []),
      requests: requests ?? ok(const []),
      children: children ?? ok(const []),
      news: ok(const []),
      promotions: ok(const []),
    );

void main() {
  test('a valid ticket comes first, even when a booking is confirmed', () {
    final plan = choosePriority(
      _snap(
        tickets: ok([_ticket(visit: DateTime(2099, 5, 10))]),
        requests: ok([_req(RequestStatus.booked, date: DateTime(2099, 6, 1))]),
      ),
      today: _today,
    );
    expect(plan.kind, V1HeroKind.validTicket);
  });

  test('a ticket that was used or is for a past day is not "valid"', () {
    final plan = choosePriority(
      _snap(tickets: ok([_ticket(status: 'redeemed'), _ticket(visit: DateTime(2099, 5, 1))])),
      today: _today,
    );
    expect(plan.kind, isNot(V1HeroKind.validTicket));
  });

  test('a booked request is shown with the status the centre set, not as a confirmed reservation', () {
    final plan = choosePriority(
      _snap(requests: ok([_req(RequestStatus.booked, date: DateTime(2099, 6, 1))])),
      today: _today,
    );
    expect(plan.kind, V1HeroKind.bookingRequest);
    expect(plan.request!.status, RequestStatus.booked);
  });

  test('a request whose requested day has passed is not shown as upcoming', () {
    final plan = choosePriority(
      _snap(requests: ok([_req(RequestStatus.booked, date: DateTime(2099, 5, 1))])),
      today: _today,
    );
    expect(plan.kind, isNot(V1HeroKind.bookingRequest));
  });

  test('a completed or dropped request is not shown as active', () {
    for (final status in [RequestStatus.completed, RequestStatus.lost, RequestStatus.cancelled, RequestStatus.closed]) {
      final plan = choosePriority(
        _snap(requests: ok([_req(status, date: DateTime(2099, 6, 1))])),
        today: _today,
      );
      expect(plan.kind, isNot(V1HeroKind.bookingRequest), reason: status.name);
    }
  });

  test('an open request shows its real status', () {
    final plan = choosePriority(
      _snap(requests: ok([_req(RequestStatus.contacted, date: DateTime(2099, 6, 1))])),
      today: _today,
    );
    expect(plan.kind, V1HeroKind.bookingRequest);
    expect(plan.request!.status, RequestStatus.contacted);
  });

  test('a new client with no data gets the welcome, never invented data', () {
    expect(choosePriority(_snap(), today: _today).kind, V1HeroKind.newClient);
  });

  test('children without any ticket or booking give the services hero', () {
    final plan = choosePriority(
      _snap(children: ok([Child(id: 'c', name: 'Алина', birthDate: DateTime(2019, 1, 1), gender: ChildGender.female)])),
      today: _today,
    );
    expect(plan.kind, V1HeroKind.services);
  });

  test('a failed block that decides the hero never claims that the family has nothing', () {
    final plan = choosePriority(_snap(tickets: bad()), today: _today);
    expect(plan.kind, V1HeroKind.services);
    expect(choosePriority(_snap(requests: bad()), today: _today).kind, V1HeroKind.services);
  });

  test('the next birthday is this year or next year, never in the past', () {
    final child = Child(id: 'c', name: 'Алина', birthDate: DateTime(2019, 3, 1), gender: ChildGender.female);
    expect(nextBirthday(child, DateTime(2099, 2, 1)), DateTime(2099, 3, 1));
    expect(nextBirthday(child, DateTime(2099, 4, 1)), DateTime(2100, 3, 1));
  });
}
