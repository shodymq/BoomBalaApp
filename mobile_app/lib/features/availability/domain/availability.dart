/// Frozen FastAPI availability shape (docs/architecture/UNIFIED_API_V1.md, section 7). Ids are strings from the catalog.
enum AvailabilityStatus { free, busy }

class AvailabilityRoom {
  const AvailabilityRoom({required this.id, required this.name});

  final String id;
  final String name;
}

class AvailabilitySlot {
  const AvailabilitySlot({
    required this.id,
    required this.code,
    required this.startsAt,
    required this.endsAt,
  });

  final String id;
  final String code;
  final String startsAt;
  final String endsAt;
}

class AvailabilityCell {
  const AvailabilityCell({
    required this.date,
    required this.roomId,
    required this.slotId,
    required this.status,
  });

  /// YYYY-MM-DD.
  final String date;
  final String roomId;
  final String slotId;
  final AvailabilityStatus status;
}

class AvailabilityPackage {
  const AvailabilityPackage({
    required this.id,
    required this.name,
    this.priceKzt,
    this.priceSource,
  });

  final String id;
  final String name;

  /// null means "no price known": it is shown as unknown, never as 0 or as a tariff.
  final int? priceKzt;
  final String? priceSource;
}

class AvailabilityResponse {
  const AvailabilityResponse({
    required this.branchId,
    required this.date,
    required this.month,
    required this.rooms,
    required this.slots,
    required this.availability,
    required this.packages,
  });

  final String branchId;

  /// Set for a day answer, null for a month answer.
  final String? date;

  /// Set for a month answer ("YYYY-MM"), null for a day answer.
  final String? month;
  final List<AvailabilityRoom> rooms;
  final List<AvailabilitySlot> slots;
  final List<AvailabilityCell> availability;
  final List<AvailabilityPackage> packages;
}
