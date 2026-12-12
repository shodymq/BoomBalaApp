import 'phone_password_auth.dart';

enum PasswordProblem { tooShort, tooLong }

/// V2 password rules: only a length range (Unicode code points, from the
/// server config; default 12..128), no composition rules, no trimming, no
/// normalization. Spaces and any Unicode
/// are allowed; the string is sent exactly as typed.
abstract final class PasswordRules {
  static int length(String password) => password.runes.length;

  static PasswordProblem? validate(String password, PasswordPolicy policy) {
    final n = length(password);
    if (n < policy.minLength) return PasswordProblem.tooShort;
    if (n > policy.maxLength) return PasswordProblem.tooLong;
    return null;
  }
}
