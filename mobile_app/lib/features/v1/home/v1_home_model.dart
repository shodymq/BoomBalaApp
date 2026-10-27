import '../../children/domain/child.dart';
import '../../news/domain/news_item.dart';
import '../../promotions/domain/promotion_offer.dart';
import '../../request_history/domain/request_history_item.dart';
import '../../requests/domain/request_status.dart';
import '../../requests/domain/request_type.dart';
import '../../tickets/domain/issued_ticket.dart';

/// One block of the home. A block is loaded or failed on its own; a failed block never blanks the others, and it is
/// never shown as "empty" (an empty list is a real answer, a failure is not).
class V1Block<T> {
  const V1Block.loaded(T this.value) : failed = false;
  const V1Block.failed()
      : value = null,
        failed = true;

  final T? value;
  final bool failed;
}

/// Everything the home can show, as the server answered. No field is filled in on the device.
class V1HomeSnapshot {
  const V1HomeSnapshot({
    required this.tickets,
    required this.requests,
    required this.children,
    required this.news,
    required this.promotions,
  });

  final V1Block<List<IssuedTicket>> tickets;
  final V1Block<List<RequestHistoryItem>> requests;
  final V1Block<List<Child>> children;
  final V1Block<List<NewsItem>> news;
  final V1Block<List<PromotionOffer>> promotions;
}

/// What the hero of the home is about. The first matching one wins; it is the most important thing for this family now.
enum V1HeroKind { validTicket, bookingRequest, newClient, services }

class V1HeroPlan {
  const V1HeroPlan(this.kind, {this.ticket, this.request});

  final V1HeroKind kind;
  final IssuedTicket? ticket;
  final RequestHistoryItem? request;
}

/// A birthday request the family still has in hand: the centre has not finished or dropped it, and its requested day is
/// not in the past. The parent API carries request status only, not the reservation, so this never claims that a
/// reservation exists: the hero shows the status the centre set.
bool isActiveBirthdayRequest(RequestHistoryItem item, DateTime today) {
  if (item.type != RequestType.birthdayRequest) return false;
  final closed = switch (item.status) {
    RequestStatus.completed || RequestStatus.lost || RequestStatus.closed || RequestStatus.cancelled => true,
    _ => false,
  };
  if (closed) return false;
  final date = item.requestedDate;
  return date == null || !_dayOnly(date).isBefore(_dayOnly(today));
}

DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// The priority of the home, from real data only.
V1HeroPlan choosePriority(V1HomeSnapshot s, {required DateTime today}) {
  final tickets = s.tickets.value ?? const <IssuedTicket>[];
  final validTickets = tickets.where((t) {
    if (!t.isIssued) return false;
    final visit = t.visitDate;
    return visit == null || !_dayOnly(visit).isBefore(_dayOnly(today));
  }).toList()
    ..sort((a, b) => (a.visitDate ?? a.issuedAt).compareTo(b.visitDate ?? b.issuedAt));
  if (validTickets.isNotEmpty) return V1HeroPlan(V1HeroKind.validTicket, ticket: validTickets.first);

  final requests = s.requests.value ?? const <RequestHistoryItem>[];
  final active = requests.where((r) => isActiveBirthdayRequest(r, today)).toList()
    ..sort((a, b) => (a.requestedDate ?? a.createdAt).compareTo(b.requestedDate ?? b.createdAt));
  if (active.isNotEmpty) return V1HeroPlan(V1HeroKind.bookingRequest, request: active.first);

  // A block that decides the hero failed: the home must not claim "nothing here" (the family may well have tickets or
  // bookings). It falls back to the neutral offer of services.
  if (s.tickets.failed || s.requests.failed) return const V1HeroPlan(V1HeroKind.services);

  final hasChildren = (s.children.value ?? const <Child>[]).isNotEmpty;
  final hasAnything = tickets.isNotEmpty || requests.isNotEmpty || hasChildren;
  return V1HeroPlan(hasAnything ? V1HeroKind.services : V1HeroKind.newClient);
}

/// The next birthday of a child on or after [today]. Null when the birth date is unknown.
DateTime? nextBirthday(Child child, DateTime today) {
  final t = _dayOnly(today);
  var candidate = DateTime(t.year, child.birthDate.month, child.birthDate.day);
  if (candidate.isBefore(t)) candidate = DateTime(t.year + 1, child.birthDate.month, child.birthDate.day);
  return candidate;
}
