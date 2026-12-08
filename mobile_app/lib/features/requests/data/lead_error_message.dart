/// User-facing text for lead (birthday / contact) responses that a retry
/// will not fix. Returns null for everything else, so callers keep their
/// existing fallback.
///
/// The backend answers `{"error": {"code": ...}}`: `lead_intake_disabled`
/// (503) while the server-side intake switch is off, 429 when the per-parent
/// limit is reached.
String? leadErrorMessage(int statusCode, Map<String, dynamic>? json) {
  final error = json?['error'];
  final code = error is Map<String, dynamic> ? error['code'] : null;
  if (code == 'lead_intake_disabled' || statusCode == 503) {
    return 'Онлайн-заявки пока не принимаются. Позвоните или напишите '
        'в Boom Bala — контакты филиала есть в приложении.';
  }
  if (statusCode == 429) {
    return 'Слишком много заявок подряд. Попробуйте позже или позвоните '
        'в Boom Bala.';
  }
  return null;
}
