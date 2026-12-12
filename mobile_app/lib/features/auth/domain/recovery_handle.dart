/// Account key (recovery handle) format, verified against the real backend
/// (profile_a_credentials.py): 26 Base32 characters from
/// `0123456789ABCDEFGHJKMNPQRSTVWXYZ` plus ONE check character = the alphabet
/// symbol at index `sum((i+1) * index(char_i)) mod 32` over the 26 body
/// characters (27 total). The server returns it grouped by 5 with dashes. The server strips `-`, upper-cases, and rejects
/// anything else; this client additionally folds look-alikes O->0, I/L->1
/// before sending.
abstract final class RecoveryHandleFormat {
  static const groupSize = 5; // the server prints 5-character groups
  static const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  static const bodyLength = 26;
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
    var i = 0;
    for (final unit in body.codeUnits) {
      i++;
      acc += i * alphabet.indexOf(String.fromCharCode(unit));
    }
    return alphabet[acc % 32];
  }

  /// Body + check symbol (used by tests and fixtures).
  static String withCheck(String body) => '$body${checkOf(body)}';

  /// Local validation of an already normalized key.
  static bool isValid(String normalized) {
    if (normalized.length != bodyLength + 1) return false;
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

  /// Registration happened but "I saved the key" was never confirmed. Only a
  /// flag: the key itself is already in [save]'s secure copy.
  Future<bool> isUnconfirmed(String userId);
  Future<void> setUnconfirmed(String userId, bool value);
}
