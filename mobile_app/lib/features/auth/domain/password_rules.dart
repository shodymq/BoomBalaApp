import 'phone_password_auth.dart';

enum PasswordProblem { tooShort, tooLong }

/// V2 password rules: only a minimum length (Unicode code points, from the
/// server config), no composition rules, no trimming. Spaces and any Unicode
/// are allowed; the string is sent exactly as typed.
abstract final class PasswordRules {
  static int length(String password) => password.runes.length;

  static PasswordProblem? validate(String password, PasswordPolicy policy) {
    final n = length(password);
    if (n < policy.minLength) return PasswordProblem.tooShort;
    final max = policy.maxLength;
    if (max != null && n > max) return PasswordProblem.tooLong;
    return null;
  }
}
