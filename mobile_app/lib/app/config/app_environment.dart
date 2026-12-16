import 'package:flutter/foundation.dart';

abstract final class AppEnvironment {
  static const appEnv = String.fromEnvironment(
    'MOBILE_APP_ENV',
    defaultValue: 'development',
  );

  /// Online ticket/pass sales. Off for release V1: the payment backend stays in
  /// the repository (and is fail-closed server-side via
  /// ONLINE_PAYMENTS_ENABLED=false), but the app shows no purchase or checkout
  /// UI and makes no payment requests. Re-enable later with
  /// `--dart-define=MOBILE_ONLINE_PAYMENTS_ENABLED=true`.
  static const _onlinePaymentsRequested = bool.fromEnvironment(
    'MOBILE_ONLINE_PAYMENTS_ENABLED',
    defaultValue: false,
  );

  static bool? _onlinePaymentsTestOverride;

  static bool get onlinePaymentsEnabled =>
      _onlinePaymentsTestOverride ?? _onlinePaymentsRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set onlinePaymentsTestOverride(bool? value) {
    if (kReleaseMode) return;
    _onlinePaymentsTestOverride = value;
  }

  /// Loyalty/bonus cards on Home and Profile. Loyalty is not part of the Android
  /// V1 scope, so the cards stay hidden unless a build opts in explicitly.
  static const _loyaltyRequested = bool.fromEnvironment(
    'MOBILE_LOYALTY_VISIBLE',
    defaultValue: false,
  );

  static bool? _loyaltyTestOverride;

  static bool get loyaltyVisible => _loyaltyTestOverride ?? _loyaltyRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set loyaltyTestOverride(bool? value) {
    if (kReleaseMode) return;
    _loyaltyTestOverride = value;
  }

  /// Family module: child profiles, child onboarding, guardian consent.
  /// Out of scope for the adult Closed Testing build; OFF by default.
  static const _familyRequested = bool.fromEnvironment(
    'MOBILE_FAMILY_ENABLED',
    defaultValue: false,
  );

  static bool? _familyTestOverride;

  static bool get familyEnabled => _familyTestOverride ?? _familyRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set familyTestOverride(bool? value) {
    if (kReleaseMode) return;
    _familyTestOverride = value;
  }

  /// Birthday and contact request forms. On by default (the behaviour accepted
  /// in the release candidate); the internal-testing build switches it off with
  /// `--dart-define=MOBILE_REQUEST_FORMS_ENABLED=false` until the CRM receiver
  /// is accepted, so no lead can be stored that nobody is told about.
  static const _requestFormsRequested = bool.fromEnvironment(
    'MOBILE_REQUEST_FORMS_ENABLED',
    defaultValue: false,
  );

  static bool? _requestFormsTestOverride;

  static bool get requestFormsEnabled =>
      _requestFormsTestOverride ?? _requestFormsRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set requestFormsTestOverride(bool? value) {
    if (kReleaseMode) return;
    _requestFormsTestOverride = value;
  }

  /// Profile photo upload. OFF for the adult Closed Testing build (owner
  /// decision; the server rejects avatar writes while Adult CT is on).
  static const _avatarUploadRequested = bool.fromEnvironment(
    'MOBILE_AVATAR_UPLOAD_ENABLED',
    defaultValue: false,
  );

  static bool? _avatarUploadTestOverride;

  static bool get avatarUploadEnabled =>
      _avatarUploadTestOverride ?? _avatarUploadRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set avatarUploadTestOverride(bool? value) {
    if (kReleaseMode) return;
    _avatarUploadTestOverride = value;
  }

  /// Sign in with Apple is enabled by default in supported iOS builds.
  static const appleSignInEnabled = bool.fromEnvironment(
    'MOBILE_APPLE_SIGN_IN_ENABLED',
    defaultValue: true,
  );

  /// Explicit opt-in for the local development login. Never enough on its own:
  /// see [isDevLoginAvailable].
  static const devLoginRequested = bool.fromEnvironment(
    'MOBILE_DEV_LOGIN_ENABLED',
    defaultValue: false,
  );

  /// Dev login exists only in a debug build, with the explicit flag, in the
  /// `development` app environment, against a loopback API host. The server
  /// enforces its own guard (APP_ENV + DEV_LOGIN_ENABLED + allowed CIDR).
  static bool get isDevLoginAvailable => evaluateDevLoginAvailability(
        releaseMode: kReleaseMode,
        requested: devLoginRequested,
        environment: appEnv,
        apiBaseUrl: _configuredApiBaseUrl.isEmpty
            ? 'http://localhost:8000/api/v1/mobile'
            : _configuredApiBaseUrl,
      );

  static bool evaluateDevLoginAvailability({
    required bool releaseMode,
    required bool requested,
    required String environment,
    required String apiBaseUrl,
  }) {
    if (releaseMode || !requested) return false;
    if (environment.trim().toLowerCase() != 'development') return false;
    final uri = Uri.tryParse(apiBaseUrl.trim());
    if (uri == null || uri.scheme != 'http') return false;
    const loopback = {'localhost', '127.0.0.1', '10.0.2.2'};
    return loopback.contains(uri.host.toLowerCase());
  }

  static const _configuredApiBaseUrl = String.fromEnvironment(
    'MOBILE_API_BASE_URL',
    defaultValue: '',
  );

  static String get apiBaseUrl {
    return validateApiBaseUrl(
      environment: appEnv,
      configuredApiBaseUrl: _configuredApiBaseUrl,
      releaseMode: kReleaseMode,
    );
  }

  static String validateApiBaseUrl({
    required String environment,
    required String configuredApiBaseUrl,
    required bool releaseMode,
  }) {
    final normalizedEnvironment = environment.trim().toLowerCase();
    final configured = configuredApiBaseUrl.trim();

    if (releaseMode && normalizedEnvironment != 'production') {
      throw StateError(
        'MOBILE_APP_ENV must be production in Flutter release mode.',
      );
    }

    if (releaseMode || normalizedEnvironment == 'production') {
      final uri = Uri.tryParse(configured);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        throw StateError(
          'MOBILE_API_BASE_URL must be an explicit HTTPS URL in production.',
        );
      }
      final host = uri.host.toLowerCase();
      if (host == 'localhost' ||
          host == '127.0.0.1' ||
          host.endsWith('.invalid')) {
        throw StateError(
          'MOBILE_API_BASE_URL cannot point to localhost or a placeholder host in production.',
        );
      }
      return configured;
    }

    return configured.isEmpty
        ? 'http://localhost:8000/api/v1/mobile'
        : configured;
  }

  /// Social sign-in (Google/Apple through Clerk). OFF by default: Android V1
  /// ("Option A") is local phone + password only. When off, Clerk is never
  /// initialised, no Clerk or Google request is made, and no key or client ID
  /// is needed or compiled in. The integration code is kept for a later release.
  static const _socialAuthRequested = bool.fromEnvironment(
    'MOBILE_SOCIAL_AUTH_ENABLED',
    defaultValue: false,
  );

  static bool? _socialAuthTestOverride;

  static bool get socialAuthEnabled =>
      _socialAuthTestOverride ?? _socialAuthRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set socialAuthTestOverride(bool? value) {
    if (kReleaseMode) return;
    _socialAuthTestOverride = value;
  }

  static const clerkPublishableKey = String.fromEnvironment(
    'MOBILE_CLERK_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  static bool get hasClerkPublishableKey =>
      socialAuthEnabled && clerkPublishableKey.trim().isNotEmpty;

  static const googleServerClientId = String.fromEnvironment(
    'MOBILE_GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );

  static const googleIosClientId = String.fromEnvironment(
    'MOBILE_GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );

  static const googleIosReversedClientId = String.fromEnvironment(
    'MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID',
    defaultValue: '',
  );

  static bool? _googleConfiguredTestOverride;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set googleConfiguredTestOverride(bool? value) {
    if (kReleaseMode) return;
    _googleConfiguredTestOverride = value;
  }

  static bool get hasGoogleSignInConfig =>
      _googleConfiguredTestOverride ??
      socialAuthEnabled &&
          isGoogleSignInConfigured(
            platform: defaultTargetPlatform,
            serverClientId: googleServerClientId,
            iosClientId: googleIosClientId,
            iosReversedClientId: googleIosReversedClientId,
          );

  static bool isGoogleSignInConfigured({
    required TargetPlatform platform,
    required String serverClientId,
    required String iosClientId,
    required String iosReversedClientId,
  }) {
    if (serverClientId.trim().isEmpty) {
      return false;
    }
    if (platform == TargetPlatform.iOS) {
      return iosClientId.trim().isNotEmpty &&
          iosReversedClientId.trim().isNotEmpty;
    }
    return true;
  }

  /// WhatsApp one-time-code sign-in. OFF unless a build opts in with
  /// `--dart-define=MOBILE_WHATSAPP_OTP_ENABLED=true`; the server has its own
  /// switch (WHATSAPP_OTP_ENABLED) and refuses requests while it is off.
  static const _whatsappOtpRequested = bool.fromEnvironment(
    'MOBILE_WHATSAPP_OTP_ENABLED',
    defaultValue: false,
  );

  static bool? _whatsappOtpTestOverride;

  static bool get whatsappOtpEnabled =>
      _whatsappOtpTestOverride ?? _whatsappOtpRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set whatsappOtpTestOverride(bool? value) {
    if (kReleaseMode) return;
    _whatsappOtpTestOverride = value;
  }

  /// Auth V2 phone + password. OFF by default and never switched on by a
  /// release build on its own: it needs
  /// `--dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED=true`, and the server has
  /// its own per-flow flags (see PhoneV2Config).
  static const _phonePasswordV2Requested = bool.fromEnvironment(
    'MOBILE_PHONE_PASSWORD_V2_ENABLED',
    defaultValue: false,
  );

  static bool? _phonePasswordV2TestOverride;

  static bool get phonePasswordV2Enabled =>
      _phonePasswordV2TestOverride ?? _phonePasswordV2Requested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set phonePasswordV2TestOverride(bool? value) {
    if (kReleaseMode) return;
    _phonePasswordV2TestOverride = value;
  }

  static const _useMockBirthdayRequests = bool.fromEnvironment(
    'MOBILE_USE_MOCK_BIRTHDAY_REQUESTS',
    defaultValue: false,
  );

  static bool get isDevelopment => appEnv.trim().toLowerCase() == 'development';

  static bool get isProduction => appEnv.trim().toLowerCase() == 'production';

  static bool get isTest =>
      appEnv.trim().toLowerCase() == 'test' ||
      appEnv.trim().toLowerCase() == 'testing';

  /// Firebase (push) is OFF unless a build explicitly opts in with
  /// `--dart-define=MOBILE_FIREBASE_ENABLED=true`. The committed Firebase
  /// client files point at the PRODUCTION project, so a staging build must
  /// never register push tokens there; forgetting the flag fails safe (no
  /// push) instead of polluting production.
  static const firebaseEnabled = bool.fromEnvironment(
    'MOBILE_FIREBASE_ENABLED',
    defaultValue: false,
  );

  /// Kazakh-language legal documents. Empty = fall back to the RU URL.
  static const privacyPolicyUrlKk = String.fromEnvironment(
    'MOBILE_PRIVACY_POLICY_URL_KK',
    defaultValue: '',
  );
  static const termsUrlKk = String.fromEnvironment(
    'MOBILE_TERMS_URL_KK',
    defaultValue: '',
  );

  /// Version of the Terms of Use the user accepts at registration.
  static const _termsVersionRequested = String.fromEnvironment(
    'MOBILE_TERMS_VERSION',
    defaultValue: '',
  );

  static String? _termsVersionTestOverride;

  static String get termsVersion =>
      _termsVersionTestOverride ?? _termsVersionRequested;

  /// Tests only. Ignored in release builds.
  @visibleForTesting
  static set termsVersionTestOverride(String? value) {
    if (kReleaseMode) return;
    _termsVersionTestOverride = value;
  }

  static String legalUrl({required bool privacy, required bool kk}) {
    final ru = (privacy ? privacyPolicyUrl : termsUrl).trim();
    final kz = (privacy ? privacyPolicyUrlKk : termsUrlKk).trim();
    return kk && kz.isNotEmpty ? kz : ru;
  }

  static const privacyPolicyUrl = String.fromEnvironment(
    'MOBILE_PRIVACY_POLICY_URL',
    defaultValue: '',
  );

  /// Optional link to the terms of use shown on the Welcome screen.
  static const termsUrl = String.fromEnvironment(
    'MOBILE_TERMS_URL',
    defaultValue: '',
  );

  /// Public web page that explains how to delete the account and its data (the
  /// same URL goes into Play Console "Account deletion"). Optional in the app:
  /// the link is hidden when empty. It must be an https URL when set.
  static const deleteAccountUrl = String.fromEnvironment(
    'MOBILE_DELETE_ACCOUNT_URL',
    defaultValue: '',
  );

  static bool get hasDeleteAccountUrl =>
      Uri.tryParse(deleteAccountUrl.trim())?.scheme == 'https';

  /// Version of the separate parent/legal-guardian consent for children's data.
  /// Approved by legal like the account consent; production refuses a draft or
  /// placeholder value, the same markers as the backend.
  static const childConsentVersion = String.fromEnvironment(
    'MOBILE_CHILD_CONSENT_VERSION',
    defaultValue: 'v1-pending-legal',
  );

  static const privacyConsentVersion = String.fromEnvironment(
    'MOBILE_PRIVACY_CONSENT_VERSION',
    defaultValue: 'v1-pending-legal',
  );

  static void validateReleaseConfiguration() {
    // Accessing apiBaseUrl performs the existing production API validation.
    apiBaseUrl;
    validatePrivacyConfiguration(
      environment: appEnv,
      releaseMode: kReleaseMode,
      configuredUrl: privacyPolicyUrl,
      consentVersion: privacyConsentVersion,
    );
    validateSignInMethods(
      environment: appEnv,
      social: socialAuthEnabled,
      phonePassword: phonePasswordV2Enabled,
    );
    if (familyEnabled) {
      validateChildConsentVersion(
        environment: appEnv,
        releaseMode: kReleaseMode,
        version: childConsentVersion,
      );
    }
    if (socialAuthEnabled &&
        (isProduction || appEnv.trim().toLowerCase() == 'staging')) {
      if (!hasClerkPublishableKey) {
        throw StateError(
          'MOBILE_CLERK_PUBLISHABLE_KEY is required in production.',
        );
      }
      if (!hasGoogleSignInConfig) {
        throw StateError(
          'Google sign-in client IDs are required in production.',
        );
      }
    }
  }

  static void validatePrivacyConfiguration({
    required String environment,
    required bool releaseMode,
    required String configuredUrl,
    required String consentVersion,
  }) {
    final normalizedEnvironment = environment.trim().toLowerCase();
    if (!releaseMode && normalizedEnvironment != 'production') return;

    final uri = Uri.tryParse(configuredUrl.trim());
    final invalidHost = uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.host == 'localhost' ||
        uri.host == '127.0.0.1' ||
        uri.host == 'example.com' ||
        uri.host.endsWith('.example.com') ||
        uri.host == 'example.org' ||
        uri.host.endsWith('.example.org') ||
        uri.host == 'example.net' ||
        uri.host.endsWith('.example.net') ||
        uri.host.endsWith('.invalid');
    if (invalidHost) {
      throw StateError(
        'MOBILE_PRIVACY_POLICY_URL must be an explicit HTTPS URL in production.',
      );
    }

    // Same markers as the backend's is_placeholder_consent_version, so a
    // build that passes here is not rejected at onboarding (422).
    const placeholderMarkers = [
      'pending',
      'placeholder',
      'todo',
      'draft',
      'example',
      'tbd',
    ];
    final normalizedVersion = consentVersion.trim().toLowerCase();
    if (normalizedVersion.isEmpty ||
        placeholderMarkers.any(normalizedVersion.contains)) {
      throw StateError(
        'MOBILE_PRIVACY_CONSENT_VERSION must be an approved version in production.',
      );
    }
  }

  /// A store build with no sign-in method would be unusable.
  static void validateSignInMethods({
    required String environment,
    required bool social,
    required bool phonePassword,
  }) {
    final e = environment.trim().toLowerCase();
    if ((e == 'production' || e == 'staging') && !social && !phonePassword) {
      throw StateError(
        'No sign-in method is enabled: set MOBILE_PHONE_PASSWORD_V2_ENABLED=true '
        'or MOBILE_SOCIAL_AUTH_ENABLED=true.',
      );
    }
  }

  static void validateChildConsentVersion({
    required String environment,
    required bool releaseMode,
    required String version,
  }) {
    if (!releaseMode && environment.trim().toLowerCase() != 'production') {
      return;
    }
    const markers = [
      'pending',
      'placeholder',
      'todo',
      'draft',
      'example',
      'tbd'
    ];
    final v = version.trim().toLowerCase();
    if (v.isEmpty || markers.any(v.contains)) {
      throw StateError(
        'MOBILE_CHILD_CONSENT_VERSION must be an approved version in production.',
      );
    }
  }

  static bool? _fixturesTestOverride;

  /// Tests only (ignored in release builds): lets a test behave like a store
  /// build, where seed data and mock repositories must never be used.
  @visibleForTesting
  static set fixturesTestOverride(bool? value) {
    if (kReleaseMode) return;
    _fixturesTestOverride = value;
  }

  static bool get allowsDevelopmentFixtures =>
      _fixturesTestOverride ?? (isDevelopment || isTest);

  static bool get useMockBirthdayRequests =>
      allowsDevelopmentFixtures && _useMockBirthdayRequests;

  static const defaultCity = String.fromEnvironment(
    'MOBILE_DEFAULT_CITY',
    defaultValue: 'Shymkent',
  );
}
