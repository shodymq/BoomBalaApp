import '../../../core/api/api_client.dart';
import '../../../core/utils/result.dart';
import '../domain/availability.dart';
import '../domain/availability_parser.dart';

/// Reads the frozen public availability contract. A failed call is a Failure, never an empty calendar.
class ApiAvailabilityRepository {
  const ApiAvailabilityRepository({required ApiClient apiClient}) : _apiClient = apiClient;

  final ApiClient _apiClient;

  Future<Result<AvailabilityResponse>> day({required String branchId, required String date}) {
    return _get('/public/availability?branchId=${Uri.encodeQueryComponent(branchId)}&date=$date');
  }

  Future<Result<AvailabilityResponse>> month({required String branchId, required String month}) {
    return _get('/public/availability?branchId=${Uri.encodeQueryComponent(branchId)}&month=$month');
  }

  Future<Result<AvailabilityResponse>> _get(String path) async {
    try {
      final response = await _apiClient.getJson(path);
      if (!response.isSuccess) {
        return const Failure('Календарь временно недоступен');
      }
      final json = response.jsonBody;
      if (json == null) {
        return const Failure('Календарь временно недоступен');
      }
      return Success(parseAvailability(json));
    } on AvailabilityContractException {
      return const Failure('Календарь временно недоступен');
    } catch (_) {
      return const Failure('Календарь временно недоступен');
    }
  }
}
