import '../domain/mobile_auth_session.dart';
import 'mobile_auth_api_models.dart';
import 'mobile_auth_session_storage.dart';

/// What a V2 completion returned: a replacement session, or the explicit
/// instruction to sign in again (`reauthenticationRequired:true`).
class SessionBundleOutcome {
  const SessionBundleOutcome.replaced(MobileAuthSession this.session)
      : reauthenticationRequired = false;
  const SessionBundleOutcome.reauthenticationRequired()
      : session = null,
        reauthenticationRequired = true;

  final MobileAuthSession? session;
  final bool reauthenticationRequired;
}

/// Parses `{session: MobileAuthResponse+authState}`, the flat form, or
/// `{reauthenticationRequired:true}`; null when the body has none of them.
SessionBundleOutcome? parseSessionBundle(
  Map<String, dynamic>? body, {
  required DateTime now,
}) {
  if (body == null) return null;
  final flat = unwrapSessionBody(body);
  if (flat != null) {
    try {
      final session = TokenResponseDto.fromJson(flat).toDomain(verifiedAt: now);
      if (session.accessToken.isEmpty ||
          session.refreshToken.isEmpty ||
          (session.user?.id ?? '').isEmpty) {
        return null;
      }
      return SessionBundleOutcome.replaced(session);
    } catch (_) {
      return null;
    }
  }
  if (body['reauthenticationRequired'] == true) {
    return const SessionBundleOutcome.reauthenticationRequired();
  }
  return null;
}

/// Persists a replacement bundle through the ONE session storage.
///
/// Throws [SessionSupersededException] for a stale answer and
/// [SessionPersistenceException] when the disk write could not be confirmed
/// (the session is still kept in memory by the storage).
Future<SessionBundleOutcome> applySessionBundle(
  MobileAuthSessionStorage storage,
  SessionBundleOutcome outcome, {
  required int epochAtRequest,
}) async {
  final session = outcome.session;
  if (session != null) {
    await storage.applyBundle(session, epochAtRequest: epochAtRequest);
  }
  return outcome;
}
