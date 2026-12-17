abstract interface class BirthdayAvailabilityRepository {
  Future<Map<DateTime, int>> freeSlotsByDay(String branchId, DateTime month);
}
