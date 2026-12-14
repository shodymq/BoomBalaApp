import 'package:flutter/services.dart';

import 'kz_phone.dart';

/// Formats typed digits as `+7 (7XX) XXX-XX-XX`. Accepts pasted `8…`, `7…`,
/// `+7…` and plain 10-digit input. The value sent to the server is always
/// `normalizeKzMobile(text)` (`+7XXXXXXXXXX`), never the masked text.
class KzPhoneMaskFormatter extends TextInputFormatter {
  const KzPhoneMaskFormatter();

  static String nationalDigits(String raw) {
    var d = raw.replaceAll(RegExp(r'\D'), '');
    if (raw.trimLeft().startsWith('+') && d.startsWith('7')) {
      d = d.substring(1);
    } else if (d.length >= 11 && (d.startsWith('7') || d.startsWith('8'))) {
      // Pasted `8…` / `7…` with the country digit. Every KZ mobile prefix
      // starts with 7, so shorter input is already national digits.
      d = d.substring(1);
    }
    return d.length > 10 ? d.substring(0, 10) : d;
  }

  static String format(String raw) {
    final d = nationalDigits(raw);
    if (d.isEmpty) return '';
    final b = StringBuffer('+7 (');
    b.write(d.substring(0, d.length.clamp(0, 3)));
    if (d.length >= 3) b.write(')');
    if (d.length > 3) b.write(' ${d.substring(3, d.length.clamp(3, 6))}');
    if (d.length > 6) b.write('-${d.substring(6, d.length.clamp(6, 8))}');
    if (d.length > 8) b.write('-${d.substring(8)}');
    return b.toString();
  }

  /// `+7XXXXXXXXXX` or null when not a valid KZ mobile number.
  static String? normalize(String masked) => normalizeKzMobile(masked);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = format(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
