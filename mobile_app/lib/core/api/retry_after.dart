/// Seconds to wait from an error envelope. The real backend sends
/// `error.details:[{field:'retryAfterSeconds', message:'56'}]` (string); the
/// contract fixtures also showed `error.retryAfterSeconds` (int). Both work.
int? retryAfterSecondsFromError(Map<dynamic, dynamic> error) {
  int? positive(Object? v) {
    final n = v is int ? v : (v is String ? int.tryParse(v.trim()) : null);
    return n != null && n > 0 ? n : null;
  }

  final direct = positive(error['retryAfterSeconds']);
  if (direct != null) return direct;
  final details = error['details'];
  if (details is List) {
    for (final d in details) {
      if (d is Map && d['field'] == 'retryAfterSeconds') {
        final n = positive(d['message']) ?? positive(d['value']);
        if (n != null) return n;
      }
    }
  }
  return null;
}
