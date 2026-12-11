/// Account key (recovery handle) format: case-insensitive Base32 without
/// ambiguous characters, grouped for manual entry, with one trailing check
/// symbol (contract §8 B2).
///
/// ASSUMPTION (to confirm with the backend before acceptance): the alphabet is
/// Crockford Base32 and the check symbol is Crockford's mod-37 symbol over the
/// preceding characters. The contract only says "Base32, grouped, with a check
/// symbol"; if the server picks another scheme, change [alphabet] / [checkOf]
/// here (one file) or set [verifyCheckSymbol] to false.
abstract final class RecoveryHandleFormat {
  static const groupSize = 4;
  static const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const _checkAlphabet = '$alphabet*~\$=U';
  static const verifyCheckSymbol = true;

  // Whitespace, separators and zero-width / bidi / BOM characters pasted from
  // messengers.
  static final _strip = RegExp(
    r'[\s\-_\u00A0\u1680\u180E\u2000-\u200F\u2028-\u202F\u205F-\u2064\u3000\uFEFF]',
  );

  /// What is sent to the server: separators removed, upper-case, and the
  /// Crockford look-alikes folded (O->0, I/L->1). Only this format's rules;
  /// anything else is left as is for [isValid] to reject.
  static String normalizeInput(String raw) => raw
      .replaceAll(_strip, '')
      .toUpperCase()
      .replaceAll('O', '0')
      .replaceAll('I', '1')
      .replaceAll('L', '1');

  /// The check symbol for [body] (characters of [alphabet]).
  static String checkOf(String body) {
    var acc = 0;
    for (final unit in body.codeUnits) {
      final v = alphabet.indexOf(String.fromCharCode(unit));
      acc = (acc * 32 + v) % 37;
    }
    return _checkAlphabet[acc];
  }

  /// Body + check symbol (used by tests and fixtures).
  static String withCheck(String body) => '$body${checkOf(body)}';

  /// Local validation of an already normalized key.
  static bool isValid(String normalized) {
    if (normalized.length < 2) return false;
    final body = normalized.substring(0, normalized.length - 1);
    for (final unit in body.codeUnits) {
      if (!alphabet.contains(String.fromCharCode(unit))) return false;
    }
    if (!verifyCheckSymbol) return true;
    return checkOf(body) == normalized[normalized.length - 1];
  }

  /// For showing/copying to a human only. Reversible with [normalizeInput].
  static String display(String handle) {
    final clean = handle.replaceAll(_strip, '');
    final out = StringBuffer();
    for (var i = 0; i < clean.length; i++) {
      if (i > 0 && i % groupSize == 0) out.write('-');
      out.write(clean[i]);
    }
    return out.toString();
  }
}

/// Local copy of the account key (secure storage), keyed by user id. The user
/// must still save it outside the app: `allowBackup=false`, so a reinstall
/// does not bring it back.
abstract interface class RecoveryHandleStore {
  Future<void> save(String userId, String handle);
  Future<String?> read(String userId);
  Future<void> delete(String userId);
}
