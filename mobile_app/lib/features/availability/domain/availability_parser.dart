import 'availability.dart';

/// The payload does not match the frozen contract. Thrown, never turned into a guess.
class AvailabilityContractException implements Exception {
  const AvailabilityContractException(this.field);

  final String field;

  @override
  String toString() => 'AvailabilityContractException: $field';
}

final _dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _monthRe = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');

Map<String, dynamic> _obj(Object? value, String field) {
  if (value is Map<String, dynamic>) return value;
  throw AvailabilityContractException(field);
}

List<Object?> _list(Object? value, String field) {
  if (value is List) return value.cast<Object?>();
  throw AvailabilityContractException(field);
}

String _str(Object? value, String field) {
  if (value is String && value.isNotEmpty) return value;
  throw AvailabilityContractException(field);
}

String? _optStr(Object? value, String field) {
  if (value == null) return null;
  if (value is String) return value;
  throw AvailabilityContractException(field);
}

int? _optInt(Object? value, String field) {
  if (value == null) return null;
  if (value is int && value >= 0) return value;
  throw AvailabilityContractException(field);
}

/// Parses a day or a month answer. Unknown statuses, missing arrays and malformed dates are contract errors.
AvailabilityResponse parseAvailability(Object? json) {
  final root = _obj(json, 'root');
  final date = _optStr(root['date'], 'date');
  final month = _optStr(root['month'], 'month');
  if (date != null && !_dateRe.hasMatch(date)) throw const AvailabilityContractException('date');
  if (month != null && !_monthRe.hasMatch(month)) throw const AvailabilityContractException('month');
  if ((date == null) == (month == null)) throw const AvailabilityContractException('date_or_month');

  final rooms = _list(root['rooms'], 'rooms').map((r) {
    final m = _obj(r, 'room');
    return AvailabilityRoom(id: _str(m['id'], 'room.id'), name: _str(m['name'], 'room.name'));
  }).toList(growable: false);

  final slots = _list(root['slots'], 'slots').map((s) {
    final m = _obj(s, 'slot');
    return AvailabilitySlot(
      id: _str(m['id'], 'slot.id'),
      code: _str(m['code'], 'slot.code'),
      startsAt: _str(m['startsAt'], 'slot.startsAt'),
      endsAt: _str(m['endsAt'], 'slot.endsAt'),
    );
  }).toList(growable: false);

  final availability = _list(root['availability'], 'availability').map((c) {
    final m = _obj(c, 'cell');
    final date = _str(m['date'], 'cell.date');
    if (!_dateRe.hasMatch(date)) throw const AvailabilityContractException('cell.date');
    final status = switch (m['status']) {
      'free' => AvailabilityStatus.free,
      'busy' => AvailabilityStatus.busy,
      _ => throw const AvailabilityContractException('cell.status'),
    };
    return AvailabilityCell(
      date: date,
      roomId: _str(m['roomId'], 'cell.roomId'),
      slotId: _str(m['slotId'], 'cell.slotId'),
      status: status,
    );
  }).toList(growable: false);

  final packages = _list(root['packages'], 'packages').map((p) {
    final m = _obj(p, 'package');
    return AvailabilityPackage(
      id: _str(m['id'], 'package.id'),
      name: _str(m['name'], 'package.name'),
      priceKzt: _optInt(m['priceKzt'], 'package.priceKzt'),
      priceSource: _optStr(m['priceSource'], 'package.priceSource'),
    );
  }).toList(growable: false);

  return AvailabilityResponse(
    branchId: _str(root['branchId'], 'branchId'),
    date: date,
    month: month,
    rooms: rooms,
    slots: slots,
    availability: availability,
    packages: packages,
  );
}
