/// Sign-in methods linked to the one family account (backend:
/// /mobile/me/sign-in-methods). Google and Apple are Clerk identities; the
/// verified phone lives on the account itself.
class SignInIdentity {
  const SignInIdentity({
    required this.id,
    required this.method,
    this.createdAt,
  });

  final String id;

  /// 'google' | 'apple' | 'email' | 'unknown' (display only).
  final String method;
  final DateTime? createdAt;
}

class SignInMethods {
  const SignInMethods({
    required this.identities,
    this.phone,
    this.phoneSignIn = false,
  });

  final List<SignInIdentity> identities;

  /// The verified phone, if any.
  final String? phone;

  /// Whether that phone is itself a working sign-in method (server decides).
  final bool phoneSignIn;

  bool has(String method) => identities.any((i) => i.method == method);

  /// Mirrors the server's last-method guard so the UI can disable the action;
  /// the server remains authoritative (409 last_sign_in_method).
  bool canUnlink(String identityId) =>
      identities.any((i) => i.id == identityId) &&
      (identities.length - 1 + (phoneSignIn ? 1 : 0)) >= 1;
}

/// A sign-in methods call failed. [code] is the server's machine code
/// (`identity_belongs_to_other_account`, `last_sign_in_method`,
/// `reauthentication_failed`, `sign_in_method_removal_pending`, ...) or a client
/// code (`network`, `not_signed_in`, `bad_response`). The UI localises it.
class SignInMethodsException implements Exception {
  const SignInMethodsException(this.code);

  final String code;

  @override
  String toString() => 'SignInMethodsException($code)';
}

/// Proof of a fresh sign-in, required to remove a method: a Clerk session from
/// a NEW Google/Apple sign-in, or a WhatsApp re-auth code.
class SignInProof {
  const SignInProof.clerk(String this.clerkSessionToken)
      : phoneVerificationId = null,
        phoneCode = null;

  const SignInProof.phone({
    required String this.phoneVerificationId,
    required String this.phoneCode,
  }) : clerkSessionToken = null;

  final String? clerkSessionToken;
  final String? phoneVerificationId;
  final String? phoneCode;

  Map<String, String> toJson() => {
        if (clerkSessionToken != null) 'clerkSessionToken': clerkSessionToken!,
        if (phoneVerificationId != null)
          'phoneVerificationId': phoneVerificationId!,
        if (phoneCode != null) 'phoneCode': phoneCode!,
      };
}

abstract interface class SignInMethodsRepository {
  Future<SignInMethods> list();

  /// Links the Clerk identity behind [freshClerkSessionToken] (a new Google or
  /// Apple sign-in done for this action). Never merges accounts.
  Future<SignInMethods> linkClerk(String freshClerkSessionToken);

  Future<SignInMethods> unlink(String identityId, SignInProof proof);

  /// Replaces the verified phone. [verificationId]/[code] come from a link
  /// code sent to the NEW number; [freshClerkSessionToken] is a new Google or
  /// Apple sign-in of this account. Other devices are signed out.
  Future<SignInMethods> changePhone({
    required String phone,
    required String verificationId,
    required String code,
    required String freshClerkSessionToken,
  });
}
