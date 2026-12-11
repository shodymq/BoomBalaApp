import 'package:flutter/services.dart';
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

  group('password rules', () {
    const policy = PasswordPolicy();
    test('min 15 code points, no composition rules, no trim', () {
      expect(PasswordRules.validate('a' * 14, policy), PasswordProblem.tooShort);
      expect(PasswordRules.validate('a' * 15, policy), isNull);
      expect(PasswordRules.validate(' ' * 15, policy), isNull);
      expect(PasswordRules.validate('123456789012345', policy), isNull);
    });
    test('counts Unicode code points, not UTF-16 units', () {
      expect(PasswordRules.validate('😀' * 15, policy), isNull);
      expect(PasswordRules.validate('😀' * 14, policy), PasswordProblem.tooShort);
      expect(PasswordRules.validate('қазақстан-пароль-1', policy), isNull);
    });
    test('max only when the server states one', () {
      const capped = PasswordPolicy(maxLength: 20);
      expect(PasswordRules.validate('a' * 21, capped), PasswordProblem.tooLong);
      expect(PasswordRules.validate('a' * 500, policy), isNull);
    });
  });

  group('recovery handle format', () {
    test('display groups by 4 and normalizeInput reverses it', () {
      const raw = 'AbCd1234wxyz9876';
      final shown = RecoveryHandleFormat.display(raw);
      expect(shown, 'AbCd 1234 wxyz 9876');
      expect(RecoveryHandleFormat.normalizeInput(shown), raw);
    });
    test('input cleanup removes spaces/invisibles but never changes case',
        () {
      expect(
          RecoveryHandleFormat.normalizeInput(' Ab​Cd \n12 34﻿'),
          'AbCd1234');
    });
  });
}
