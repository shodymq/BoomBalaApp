/// Kazakhstan mobile numbers only; mirrors backend `kz_phone.py` (the server
/// stays authoritative). Returns `+7XXXXXXXXXX` or null.
const kzMobilePrefixes = {
  '700', '701', '702', '705', '706', '707', '708', //
  '747', '750', '751', '760', '761', '762', '763',
  '771', '775', '776', '777', '778',
};

String? normalizeKzMobile(String raw) {
  var v = raw.replaceAll(RegExp(r'[\s\-().]'), '');
  if (v.isEmpty || v.length > 18) return null;
  String national;
  if (v.startsWith('+')) {
    v = v.substring(1);
    if (!v.startsWith('7')) return null;
    national = v.substring(1);
  } else if ((v.startsWith('8') || v.startsWith('7')) && v.length == 11) {
    national = v.substring(1);
  } else if (v.length == 10) {
    national = v;
  } else {
    return null;
  }
  if (!RegExp(r'^\d{10}$').hasMatch(national)) return null;
  if (!kzMobilePrefixes.contains(national.substring(0, 3))) return null;
  return '+7$national';
}
