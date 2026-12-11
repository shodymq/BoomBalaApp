import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/password_rules.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_mask.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/domain/recovery_handle.dart';

void main() {
  group('phone mask', () {
    String typed(String s) => const KzPhoneMaskFormatter()
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: s))
        .text;

    test('progressive formatting', () {
      expect(typed(''), '');
      expect(typed('7'), '+7 (7');
      expect(typed('701'), '+7 (701)');
      expect(typed('7011234'), '+7 (701) 123-4');
      expect(typed('7011234567'), '+7 (701) 123-45-67');
    });
    test('paste of 8…, +7…, 7… and extra digits', () {
      for (final raw in [
        '87011234567',
        '+77011234567',
        '77011234567',
        '+7 701 123 45 67',
      ]) {
        expect(typed(raw), '+7 (701) 123-45-67', reason: raw);
      }
    });
    test('masked text normalizes through normalizeKzMobile', () {
      expect(KzPhoneMaskFormatter.normalize('+7 (701) 123-45-67'),
          '+77011234567');
      expect(KzPhoneMaskFormatter.normalize('+7 (701) 123-4'), isNull);
      expect(KzPhoneMaskFormatter.normalize('+7 (799) 123-45-67'), isNull);
    });
  });

  group('password rules (12..128 code points)', () {
    const policy = PasswordPolicy();
    test('defaults are 12 and 128', () {
      expect(policy.minLength, 12);
      expect(policy.maxLength, 128);
    });
    test('boundaries 11 / 12 / 128 / 129', () {
      expect(PasswordRules.validate('a' * 11, policy), PasswordProblem.tooShort);
      expect(PasswordRules.validate('a' * 12, policy), isNull);
      expect(PasswordRules.validate('a' * 128, policy), isNull);
      expect(PasswordRules.validate('a' * 129, policy), PasswordProblem.tooLong);
    });
    test('no composition rules and no trimming', () {
      expect(PasswordRules.validate(' ' * 12, policy), isNull);
      expect(PasswordRules.validate('123456789012', policy), isNull);
      expect(PasswordRules.validate('аааааааааааа', policy), isNull);
      expect(PasswordRules.validate(' ${'a' * 10} ', policy), isNull);
      expect(PasswordRules.validate(' ${'a' * 9} ', policy),
          PasswordProblem.tooShort);
    });
    test('counts Unicode code points, not UTF-16 units', () {
      expect(PasswordRules.validate('😀' * 12, policy), isNull);
      expect(PasswordRules.validate('😀' * 11, policy), PasswordProblem.tooShort);
      expect(PasswordRules.validate('😀' * 128, policy), isNull);
      expect(PasswordRules.validate('😀' * 129, policy), PasswordProblem.tooLong);
      expect(PasswordRules.validate('қазақ пароль 1', policy), isNull);
    });
    test('the client does not normalize (NFC vs NFD count as typed)', () {
      // "é" as e + combining acute is 2 code points; the server decides NFKC.
      expect(PasswordRules.length('e\u0301'), 2);
    });
    test('server values apply', () {
      const custom = PasswordPolicy(minLength: 14, maxLength: 20);
      expect(PasswordRules.validate('a' * 13, custom), PasswordProblem.tooShort);
      expect(PasswordRules.validate('a' * 21, custom), PasswordProblem.tooLong);
    });
  });

  group('recovery handle format (Base32 + check symbol)', () {
    const key = 'FX7K9M2PQ4R8T0VWXY3Z3';
    test('checkOf / withCheck / isValid round-trip', () {
      final body = key.substring(0, key.length - 1);
      expect(RecoveryHandleFormat.checkOf(body), '3');
      expect(RecoveryHandleFormat.withCheck(body), key);
      expect(RecoveryHandleFormat.isValid(key), isTrue);
    });
    test('a single wrong character or a wrong check symbol is caught', () {
      expect(RecoveryHandleFormat.isValid('FX7K9M2PQ4R8T0VWXY3Z4'), isFalse);
      expect(RecoveryHandleFormat.isValid('FX7K9M2PQ4R8T0VWXY3A3'), isFalse);
      expect(RecoveryHandleFormat.isValid('FX7K9M2PQ4R8T0VWXY3U3'), isFalse);
      expect(RecoveryHandleFormat.isValid(''), isFalse);
    });
    test('display groups with dashes and normalizeInput reverses it', () {
      final shown = RecoveryHandleFormat.display(key);
      expect(shown, 'FX7K-9M2P-Q4R8-T0VW-XY3Z-3');
      expect(RecoveryHandleFormat.normalizeInput(shown), key);
    });
    test('input is case-insensitive; separators, invisibles stripped', () {
      expect(
          RecoveryHandleFormat.normalizeInput(
              ' fx7k-9m2p q4r8_t0vw\u200Bxy3z\u00A03\n'),
          key);
    });
    test('look-alikes fold within the format: O->0, I/L->1', () {
      expect(RecoveryHandleFormat.normalizeInput('oilOIL'), '011011');
    });
  });
}
