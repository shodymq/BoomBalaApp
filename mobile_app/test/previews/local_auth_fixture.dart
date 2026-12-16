import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/data/secret_screen.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/onboarding/domain/onboarding_completion.dart';
import 'package:star_kids_mobile/features/onboarding/domain/onboarding_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/user_profile.dart';

const previewPhone = '+77000000000';
const previewPassword = 'violet comet fern 2048';
const previewWrongPassword = 'not the fixture password';

class LocalAuthRepository implements MobileAuthRepository {
  @override
  Future<void> clearSession() async {}

  @override
  Future<Result<void>> logout(MobileAuthSession session) async =>
      const Success(null);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only local authentication is available.');
}

class LocalPhoneRepository implements PhonePasswordRepository {
  int attempts = 0;

  @override
  Future<PhoneV2Config> config() async => const PhoneV2Config(
        loginEnabled: true,
        registrationEnabled: false,
        resumeEnabled: false,
        recoveryEnabled: false,
      );

  @override
  Future<MobileAuthSession> login({
    required String phone,
    required String password,
  }) async {
    attempts++;
    if (phone != previewPhone || password != previewPassword) {
      throw const PhonePasswordException('invalid_credentials');
    }
    return MobileAuthSession(
      user: const MobileAuthUser(id: 'preview-user', phone: previewPhone),
      phone: previewPhone,
      accessToken: '',
      refreshToken: '',
      tokenType: 'preview',
      verifiedAt: DateTime.utc(2026, 12, 16),
      authState: const AuthState(
        phoneStatus: PhoneStatus.verified,
        hasPassword: true,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Only local sign-in is available.');
}

class LocalOnboardingRepository implements OnboardingRepository {
  int reads = 0;

  @override
  Future<Result<UserProfile>> fetchProfile() async {
    reads++;
    return const Success(UserProfile(id: 'preview-user', phone: previewPhone));
  }

  @override
  Future<Result<OnboardingCompletion>> complete({
    required String firstName,
    required List<OnboardingChildDraft> children,
    required String privacyConsentVersion,
    String? childConsentVersion,
  }) async =>
      const Failure('Saving is disabled in this preview.');
}

class LocalSecretScreen implements SecretScreen {
  @override
  bool get canShare => false;

  @override
  Future<void> setSecure(bool secure) async {}

  @override
  Future<void> copySensitive(String text) async {}

  @override
  Future<void> share(String text) async {}
}
