/// Account key (recovery handle) helpers. The handle format is NOT approved
/// yet (contract blocker B2), so nothing here assumes an alphabet or length:
/// display groups characters for readability only, and input cleanup removes
/// only whitespace and invisible characters. Case is never changed.
abstract final class RecoveryHandleFormat {
  static const groupSize = 4;

  // Whitespace plus zero-width / bidi / BOM characters pasted from messengers.
  static final _strip = RegExp(
    r'[\s  ᠎ -‏ -  -⁤　﻿]',
  );

  /// What is sent to the server.
  static String normalizeInput(String raw) => raw.replaceAll(_strip, '');

  /// For showing/copying to a human only. Reversible with [normalizeInput].
  static String display(String handle) {
    final clean = normalizeInput(handle);
    final out = StringBuffer();
    for (var i = 0; i < clean.length; i++) {
      if (i > 0 && i % groupSize == 0) out.write(' ');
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
