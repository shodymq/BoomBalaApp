import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;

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

  /// Birthday and contact request forms. On by default (the behaviour accepted
  /// in the release candidate); the internal-testing build switches it off with
  /// `--dart-define=MOBILE_REQUEST_FORMS_ENABLED=false` until the CRM receiver
  /// is accepted, so no lead can be stored that nobody is told about.
  static const _requestFormsRequested = bool.fromEnvironment(
    'MOBILE_REQUEST_FORMS_ENABLED',
    defaultValue: true,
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

  /// Sign in with Apple button. On by default (production behaviour). The
  /// Personal Team "dev" flavor build has no Sign in with Apple entitlement
  /// (a free team cannot sign it), so its build passes
  /// `--dart-define=MOBILE_APPLE_SIGN_IN_ENABLED=false` to hide a button that
  /// could only fail.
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

  static const closedIphoneStaging = bool.fromEnvironment(
    'MOBILE_CLOSED_IPHONE_STAGING',
    defaultValue: false,
  );
  static const closedIphoneApi =
      'https://mobile-staging.boombala.kz:18443/api/v1/mobile';

  /// The closed staging login requires the exact private origin and an
  /// explicitly opted-in iOS Profile-dev build. Local dev login is unchanged.
  static bool get isDevLoginAvailable => evaluateDevLoginAvailability(
    releaseMode: kReleaseMode,
    requested: devLoginRequested,
    environment: appEnv,
    apiBaseUrl: _configuredApiBaseUrl.isEmpty
        ? 'http://localhost:8000/api/v1/mobile'
        : _configuredApiBaseUrl,
    closedIphoneRequested: closedIphoneStaging,
    iphoneProfileDev: _isIphoneProfileDev,
  );

  static bool get _isIphoneProfileDev =>
      kProfileMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      appFlavor == 'dev';

  /// One-tap "Войти как тестировщик" with the Secure Enclave device key.
  /// Only the explicitly opted-in iOS Profile-dev staging build against the
  /// exact private HTTPS origin; never debug, release, Android or another host.
  static bool get isStageDeviceLoginAvailable =>
      evaluateStageDeviceLoginAvailability(
        releaseMode: kReleaseMode,
        requested: devLoginRequested,
        closedIphoneRequested: closedIphoneStaging,
        environment: appEnv,
        apiBaseUrl: _configuredApiBaseUrl,
        iphoneProfileDev: _isIphoneProfileDev,
      );

  static bool evaluateStageDeviceLoginAvailability({
    required bool releaseMode,
    required bool requested,
    required bool closedIphoneRequested,
    required String environment,
    required String apiBaseUrl,
    required bool iphoneProfileDev,
  }) {
    if (releaseMode || !requested || !closedIphoneRequested) return false;
    if (!iphoneProfileDev) return false;
    if (environment.trim().toLowerCase() != 'staging') return false;
    // Exact string: no other host, port, path, scheme or query.
    return apiBaseUrl == closedIphoneApi;
  }

  static bool evaluateDevLoginAvailability({
    required bool releaseMode,
    required bool requested,
    required String environment,
    required String apiBaseUrl,
    bool closedIphoneRequested = false,
    bool iphoneProfileDev = false,
  }) {
    if (releaseMode || !requested) return false;
    final env = environment.trim().toLowerCase();
    final uri = Uri.tryParse(apiBaseUrl.trim());
    if (uri == null) return false;
    if (env == 'development') {
      const loopback = {'localhost', '127.0.0.1', '10.0.2.2'};
      return uri.scheme == 'http' && loopback.contains(uri.host.toLowerCase());
    }
    return env == 'staging' &&
        closedIphoneRequested &&
        iphoneProfileDev &&
        apiBaseUrl.trim() == closedIphoneApi;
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

  static const clerkPublishableKey = String.fromEnvironment(
    'MOBILE_CLERK_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  static bool get hasClerkPublishableKey =>
      clerkPublishableKey.trim().isNotEmpty;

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

  static bool get hasGoogleSignInConfig => isGoogleSignInConfigured(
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

  static const privacyPolicyUrl = String.fromEnvironment(
    'MOBILE_PRIVACY_POLICY_URL',
    defaultValue: '',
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
    if (requiresSocialAuthConfiguration(
      environment: appEnv,
      releaseMode: kReleaseMode,
      devLoginAvailable: isDevLoginAvailable,
    )) {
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

  /// Production and staging need Clerk and Google configured. The one
  /// exception is a non-release staging build that signs in with the
  /// synthetic dev login (iPhone dev build over the staging VPN).
  static bool requiresSocialAuthConfiguration({
    required String environment,
    required bool releaseMode,
    required bool devLoginAvailable,
  }) {
    final env = environment.trim().toLowerCase();
    if (env == 'production') return true;
    if (env != 'staging') return false;
    return releaseMode || !devLoginAvailable;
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
    final invalidHost =
        uri == null ||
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
