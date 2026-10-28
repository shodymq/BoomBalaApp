import '../../../core/api/api_client.dart';
import '../domain/mobile_auth_session.dart';
import 'mobile_auth_authorization.dart';
import 'mobile_auth_api_models.dart';
import 'mobile_auth_session_storage.dart';

/// Turns an expired access token into a fresh one for [ApiClient.onUnauthorized].
///
/// Refresh tokens are single-use: concurrent 401s share one refresh request. A caller whose access token was already
/// replaced gets the stored session without spending the refresh token again. A refresh the server rejects clears the
/// session, so the app asks for sign-in; a network failure keeps the session and returns null.
class MobileSessionRecovery {
  MobileSessionRecovery({
    required MobileAuthSessionStorage sessionStorage,
    required Future<ApiClientResponse> Function(String refreshToken) refresh,
  })  : _sessionStorage = sessionStorage,
        _refresh = refresh;

  final MobileAuthSessionStorage _sessionStorage;
  final Future<ApiClientResponse> Function(String refreshToken) _refresh;

  Future<ApiClientResponse>? _inFlightRefresh;
  Future<String?>? _inFlightRecovery;

  /// One `/auth/refresh` call per refresh token, shared by every caller that asks while it is in flight.
  Future<ApiClientResponse> refreshOnce(String refreshToken) {
    final inFlight = _inFlightRefresh;
    if (inFlight != null) return inFlight;
    final request = _refresh(refreshToken).whenComplete(() {
      _inFlightRefresh = null;
    });
    _inFlightRefresh = request;
    return request;
  }

  Future<String?> recover(String staleAuthorization) {
    final inFlight = _inFlightRecovery;
    if (inFlight != null) return inFlight;
    final request = _recover(staleAuthorization).whenComplete(() {
      _inFlightRecovery = null;
    });
    _inFlightRecovery = request;
    return request;
  }

  Future<String?> _recover(String staleAuthorization) async {
    try {
      final current = await _sessionStorage.readSession();
      if (current == null) return null;
      final currentAuthorization = buildMobileAuthAuthorizationHeader(current)['Authorization'];
      if (currentAuthorization != staleAuthorization) return currentAuthorization;

      final response = await refreshOnce(current.refreshToken);
      if (response.isSuccess) {
        final refreshed = _sessionFromTokenResponse(response.jsonBody);
        if (refreshed == null) return null;
        // A logout that ran while the refresh was in flight wins: do not resurrect the session.
        final stored = await _sessionStorage.readSession();
        if (stored == null) return null;
        await _sessionStorage.saveSession(refreshed);
        return buildMobileAuthAuthorizationHeader(refreshed)['Authorization'];
      }

      if (response.statusCode == 401) {
        final stored = await _sessionStorage.readSession();
        if (stored != null && stored.refreshToken != current.refreshToken) {
          return buildMobileAuthAuthorizationHeader(stored)['Authorization'];
        }
        await _sessionStorage.clearSession();
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  MobileAuthSession? _sessionFromTokenResponse(Map<String, dynamic>? jsonBody) {
    if (jsonBody == null) return null;
    return TokenResponseDto.fromJson(jsonBody).toDomain(verifiedAt: DateTime.now());
  }
}
