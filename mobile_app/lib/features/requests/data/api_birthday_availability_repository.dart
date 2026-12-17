import '../../../core/api/api_client.dart';
import '../domain/birthday_availability.dart';

class ApiBirthdayAvailabilityRepository
    implements BirthdayAvailabilityRepository {
  const ApiBirthdayAvailabilityRepository(this.api);

  final ApiClient api;

  @override
  Future<Map<DateTime, int>> freeSlotsByDay(
      String branchId, DateTime month) async {
    final base = Uri.parse(api.baseUrl);
    if (!base.path.endsWith('/mobile')) {
      throw StateError('The mobile API URL must end in /mobile.');
    }
    final url = base.replace(
      path:
          '${base.path.substring(0, base.path.length - '/mobile'.length)}/public/availability',
      queryParameters: {
        'branchId': branchId,
        'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
      },
    );
    final response = await api.getJson(url.toString());
    final cells = response.jsonBody?['availability'];
    if (!response.isSuccess || cells is! List) {
      throw StateError('Availability is unavailable.');
    }
    final counts = <DateTime, int>{};
    for (final cell in cells) {
      if (cell is! Map<String, dynamic> ||
          (cell['status'] != 'free' && cell['status'] != 'busy')) {
        throw const FormatException('Invalid availability cell.');
      }
      final date = DateTime.parse(cell['date'] as String);
      counts.update(date, (count) => count + (cell['status'] == 'free' ? 1 : 0),
          ifAbsent: () => cell['status'] == 'free' ? 1 : 0);
    }
    return counts;
  }
}
