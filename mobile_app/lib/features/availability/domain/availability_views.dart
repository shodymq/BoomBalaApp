import 'availability.dart';
import 'availability_parser.dart';

/// The answer cannot be used to show slots or days: a cell is missing, or it belongs to another branch or period.
/// The calendar shows an error for this; it never treats the missing place as free.
class AvailabilityIncompleteException implements Exception {
  const AvailabilityIncompleteException(this.reason);

  final String reason;

  @override
  String toString() => 'AvailabilityIncompleteException: $reason';
}

class PriceView {
  const PriceView({required this.amountKzt, required this.source});

  final int amountKzt;

  /// "base" (catalog base price), "weekday" or "date" in the frozen contract. The current backend sends "catalog_base"
  /// for the base price; both mean the same origin here. Anything else is refused.
  final String source;
}

class DaySlotView {
  const DaySlotView({required this.slot, required this.freeRooms});

  final AvailabilitySlot slot;
  final List<AvailabilityRoom> freeRooms;

  bool get isBusy => freeRooms.isEmpty;
}

class AvailabilityDayView {
  const AvailabilityDayView({
    required this.date,
    required this.slots,
    required this.prices,
  });

  final String date;
  final List<DaySlotView> slots;

  /// packageId → price, or null when the price is not known for this package and date.
  final Map<String, PriceView?> prices;
}

enum DayState { free, partial, full }

class AvailabilityMonthView {
  const AvailabilityMonthView({required this.month, required this.days});

  final String month;

  /// Every date of the month, in order, with its state.
  final Map<String, DayState> days;
}

const _priceSources = {'base', 'catalog_base', 'weekday', 'date'};

PriceView? _priceFor(AvailabilityResponse response, String packageId) {
  final pkg = response.packages.where((p) => p.id == packageId).firstOrNull;
  if (pkg == null || pkg.priceKzt == null) return null;
  final source = pkg.priceSource;
  if (source == null || !_priceSources.contains(source)) {
    throw const AvailabilityContractException('package.priceSource');
  }
  return PriceView(amountKzt: pkg.priceKzt!, source: source);
}

void _checkBranch(AvailabilityResponse response, String branchId) {
  if (response.branchId != branchId) {
    throw const AvailabilityIncompleteException('branch_mismatch');
  }
}

/// A day: every (slot, room) cell of the date must be present. Free rooms are the rooms with a "free" cell.
AvailabilityDayView buildDayView({
  required AvailabilityResponse response,
  required String branchId,
  required String date,
  required Iterable<String> packageIds,
}) {
  _checkBranch(response, branchId);
  if (response.date != date || response.month != null) {
    throw const AvailabilityIncompleteException('period_mismatch');
  }
  final cells = <String, AvailabilityStatus>{};
  for (final c in response.availability.where((c) => c.date == date)) {
    final key = '${c.roomId}|${c.slotId}';
    if (cells.containsKey(key)) throw const AvailabilityIncompleteException('duplicate_cell');
    cells[key] = c.status;
  }
  final slots = response.slots.map((slot) {
    final free = <AvailabilityRoom>[];
    for (final room in response.rooms) {
      final status = cells['${room.id}|${slot.id}'];
      if (status == null) throw AvailabilityIncompleteException('missing_cell:${room.id}|${slot.id}');
      if (status == AvailabilityStatus.free) free.add(room);
    }
    return DaySlotView(slot: slot, freeRooms: List.unmodifiable(free));
  }).toList(growable: false);
  final prices = {for (final id in packageIds) id: _priceFor(response, id)};
  return AvailabilityDayView(date: date, slots: slots, prices: prices);
}

/// A month: every date of the month with every (room, slot) cell. A day is full when no room is free in any slot,
/// partial when some are busy, and free otherwise.
AvailabilityMonthView buildMonthView({
  required AvailabilityResponse response,
  required String branchId,
  required String month,
}) {
  _checkBranch(response, branchId);
  if (response.month != month || response.date != null) {
    throw const AvailabilityIncompleteException('period_mismatch');
  }
  final year = int.parse(month.substring(0, 4));
  final monthNo = int.parse(month.substring(5, 7));
  final count = DateTime.utc(year, monthNo + 1, 0).day;
  final cells = <String, AvailabilityStatus>{};
  for (final c in response.availability) {
    if (!c.date.startsWith('$month-')) throw const AvailabilityIncompleteException('period_mismatch');
    final key = '${c.date}|${c.roomId}|${c.slotId}';
    if (cells.containsKey(key)) throw const AvailabilityIncompleteException('duplicate_cell');
    cells[key] = c.status;
  }
  final days = <String, DayState>{};
  for (var d = 1; d <= count; d++) {
    final date = '$month-${d.toString().padLeft(2, '0')}';
    var busy = 0;
    var total = 0;
    for (final slot in response.slots) {
      for (final room in response.rooms) {
        final status = cells['$date|${room.id}|${slot.id}'];
        if (status == null) throw AvailabilityIncompleteException('missing_cell:$date|${room.id}|${slot.id}');
        total++;
        if (status == AvailabilityStatus.busy) busy++;
      }
    }
    days[date] = total == 0 || busy == 0
        ? DayState.free
        : busy == total
            ? DayState.full
            : DayState.partial;
  }
  return AvailabilityMonthView(month: month, days: days);
}
