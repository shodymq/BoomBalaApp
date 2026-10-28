import 'package:flutter/foundation.dart';

abstract final class AppEnvironment {
  static const devLoginEnabled = bool.fromEnvironment(
    'MOBILE_DEV_LOGIN',
    defaultValue: false,
  );

  /// Demo (fixture) data for the V1 screens. Only for development and tests, and only when asked for explicitly with
  /// `--dart-define=MOBILE_DEMO_DATA=true`. A release build never uses it, whatever the flag says.
  static const demoDataRequested = bool.fromEnvironment(
    'MOBILE_DEMO_DATA',
    defaultValue: false,
  );

  /// Compile-time decision. In a product (release) build this is the constant `false`, so the Dart compiler drops every
  /// branch that depends on it, together with the demo fixtures it would have used. Do not turn it into a runtime getter:
  /// that would keep the fixtures in the release binary.
  static const bool demoDataCompiledIn = !bool.fromEnvironment('dart.vm.product') &&
      demoDataRequested &&
      (appEnv == 'development' || appEnv == 'test');

  static bool get demoDataAllowed => demoDataCompiledIn;

  /// Development and test builds only. In a product build this is the constant `false`: code that depends on it (for
  /// example the seed branch used before the server answers) is removed by the compiler, not merely skipped.
  /// The public availability calendar. Off until the FastAPI endpoint is deployed on the target environment.
  static const calendarEnabled = bool.fromEnvironment(
    'MOBILE_CALENDAR',
    defaultValue: false,
  );

  /// The API root (`.../api/v1`), for public routes that are not under `/mobile`.
  static String get apiRootBaseUrl {
    final base = apiBaseUrl;
    const suffix = '/mobile';
    return base.endsWith(suffix)
        ? base.substring(0, base.length - suffix.length)
        : base;
  }

  static const bool developmentFixturesCompiledIn =
      !bool.fromEnvironment('dart.vm.product') &&
      (appEnv == 'development' || appEnv == 'test');

  static bool shouldAllowDemoData({
    required bool releaseMode,
    required bool requested,
    required String appEnv,
  }) {
    if (releaseMode || !requested) return false;
    final env = appEnv.trim().toLowerCase();
    return env == 'development' || env == 'test';
  }

  /// The full Boom Bala app is the product. The simplified V1 root is a development preview only, opened explicitly with
  /// `MOBILE_V1_PREVIEW=true`. A release build never uses it, whatever the flag says.
  static const v1PreviewRequested = bool.fromEnvironment(
    'MOBILE_V1_PREVIEW',
    defaultValue: false,
  );

  static bool get useV1Root => shouldUseV1Root(
        releaseMode: kReleaseMode,
        v1PreviewRequested: v1PreviewRequested,
      );

  static bool shouldUseV1Root({
    required bool releaseMode,
    required bool v1PreviewRequested,
  }) {
    return !releaseMode && v1PreviewRequested;
  }

  /// Online ticket and pass sales. OFF by default and fail-closed: the payment gate refuses every checkout while this is
  /// false. A release build refuses to start with it on (see validateReleaseConfiguration).
  static const onlinePaymentsEnabled = bool.fromEnvironment(
    'MOBILE_ONLINE_PAYMENTS',
    defaultValue: false,
  );

  static void validateOnlinePaymentsConfiguration({
    required bool releaseMode,
    required bool configuredOnlinePaymentsEnabled,
  }) {
    if (releaseMode && configuredOnlinePaymentsEnabled) {
      throw StateError(
        'MOBILE_ONLINE_PAYMENTS must not be enabled in a release build: online sales are not approved yet.',
      );
    }
  }

  static const appEnv = String.fromEnvironment(
    'MOBILE_APP_ENV',
    defaultValue: 'development',
  );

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

  static const _useMockBirthdayRequests = bool.fromEnvironment(
    'MOBILE_USE_MOCK_BIRTHDAY_REQUESTS',
    defaultValue: false,
  );

  static bool get isDevelopment => appEnv.trim().toLowerCase() == 'development';

  static bool get isProduction => appEnv.trim().toLowerCase() == 'production';

  static bool get isTest =>
      appEnv.trim().toLowerCase() == 'test' ||
      appEnv.trim().toLowerCase() == 'testing';

  static const privacyPolicyUrl = String.fromEnvironment(
    'MOBILE_PRIVACY_POLICY_URL',
    defaultValue: '',
  );

  static const privacyConsentVersion = String.fromEnvironment(
    'MOBILE_PRIVACY_CONSENT_VERSION',
    defaultValue: 'v1-pending-legal',
  );

  static void validateReleaseConfiguration() {
    validateDevLoginConfiguration(
      releaseMode: kReleaseMode,
      configuredDevLoginEnabled: devLoginEnabled,
    );
    validateOnlinePaymentsConfiguration(
      releaseMode: kReleaseMode,
      configuredOnlinePaymentsEnabled: onlinePaymentsEnabled,
    );
    // Accessing apiBaseUrl performs the existing production API validation.
    apiBaseUrl;
    validatePrivacyConfiguration(
      environment: appEnv,
      releaseMode: kReleaseMode,
      configuredUrl: privacyPolicyUrl,
      consentVersion: privacyConsentVersion,
    );
    if (isProduction || appEnv.trim().toLowerCase() == 'staging') {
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

  static void validateDevLoginConfiguration({
    required bool releaseMode,
    required bool configuredDevLoginEnabled,
  }) {
    if (releaseMode && configuredDevLoginEnabled) {
      throw StateError('MOBILE_DEV_LOGIN must be disabled in release builds.');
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

    final normalizedVersion = consentVersion.trim().toLowerCase();
    if (normalizedVersion.isEmpty ||
        normalizedVersion.contains('pending') ||
        normalizedVersion.contains('placeholder') ||
        normalizedVersion.startsWith('v1-pending-legal')) {
      throw StateError(
        'MOBILE_PRIVACY_CONSENT_VERSION must be an approved version in production.',
      );
    }
  }

  static bool get allowsDevelopmentFixtures => isDevelopment || isTest;

  static bool get useMockBirthdayRequests =>
      allowsDevelopmentFixtures && _useMockBirthdayRequests;

  static const defaultCity = String.fromEnvironment(
    'MOBILE_DEFAULT_CITY',
    defaultValue: 'Shymkent',
  );
}
