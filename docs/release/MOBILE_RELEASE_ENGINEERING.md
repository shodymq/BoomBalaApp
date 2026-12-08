# Mobile release engineering

Base: `e38cb92` (unified auth, Integration GO). Scripts only build and verify; none of them uploads, publishes or touches a server.

| Script | Produces | Upload |
|---|---|---|
| `scripts/release/build_ios_appstore.sh` | signed `.ipa` for App Store Connect + evidence | owner, separately (Transporter or `altool`) |
| `scripts/release/build_android_release.sh production` | signed `.aab` + evidence | owner, Play Console |
| `scripts/release/verify_release_binary.sh` | PASS/FAIL report for an `.aab`, `.ipa` or `Runner.app` | — |
| `scripts/release/ios_dev_device.sh` | dev flavor on a personal iPhone (unchanged) | never |

## 1. iOS App Store archive (`build_ios_appstore.sh`)
Inputs (environment only; no file in git): `APPLE_TEAM_ID`, `MOBILE_API_BASE_URL`, `MOBILE_PRIVACY_POLICY_URL`, `MOBILE_PRIVACY_CONSENT_VERSION`, `MOBILE_CLERK_PUBLISHABLE_KEY` (`pk_live_`), `MOBILE_GOOGLE_SERVER_CLIENT_ID`, `MOBILE_GOOGLE_IOS_CLIENT_ID`; optional `BUILD_NUMBER`, `MOBILE_FIREBASE_ENABLED`, `MOBILE_REQUEST_FORMS_ENABLED`, `ASC_KEY_PATH`/`ASC_KEY_ID`/`ASC_ISSUER_ID`.

Steps:
1. Refuses: missing values, non-HTTPS / placeholder / staging URLs, a `pk_test_` key or a Clerk development host, equal Google iOS and Web client IDs, payments / WhatsApp OTP / dev login / closed staging flags, an App Store Connect key inside the repository, a dirty tree (unless `ALLOW_DIRTY=1`, which is recorded).
2. Writes the Dart defines to a 0600 temp file, deleted on exit. Forces `MOBILE_APP_ENV=production`, payments, OTP, dev login and mock data off, Apple sign-in on.
3. `flutter analyze`, `flutter test` (skip with `--skip-tests`), `flutter build ios --release --config-only`.
4. `xcodebuild archive`: scheme `Runner`, configuration `Release` (bundle `kz.boombala.app`, `Runner.entitlements`: push `production`, Sign in with Apple), automatic signing for `APPLE_TEAM_ID`, `GOOGLE_IOS_REVERSED_CLIENT_ID` derived from the iOS client ID. Existing build phases still guard the bundle id, the reversed client id and strip `NSAllowsLocalNetworking`.
5. `xcodebuild -exportArchive` with method `app-store-connect`, symbols uploaded with the build, version and build number left as built.
6. `verify_release_binary.sh <ipa> production`, then `mobile_app/build/ios-appstore/release-evidence-ios-production.txt` (git SHA, dirty count, Xcode/Flutter versions, bundle id, version, team, ipa SHA-256 and size, API host, Clerk frontend host, flags, verify result). No secrets.

Owner prerequisites: paid Apple Developer team; App ID `kz.boombala.app` with Push and Sign in with Apple; the App Store Connect app record; either Xcode signed in to that team or an App Store Connect API key (role App Manager) kept outside git. `BUILD_NUMBER` must grow for every upload.

Not verified end to end here: there is no paid team or credential on this Mac, so archive/export/sign were not run. What was run: an unsigned `flutter build ios --release` with production-shaped dummy defines, and the verifier on it (section 3).

## 2. Android AAB pipeline (`build_android_release.sh`, reviewed)
Already sound, kept as is:
- environment validation (HTTPS, placeholders, Clerk key kind and encoded host per mode, Web client ID, exact `true`/`false` flags; payments and OTP refused);
- Gradle refuses any release/profile task without the upload key, and any `applicationId` other than `kz.boombala.app`; debug signing is never used;
- after the build: `jarsigner -verify`, the signer certificate SHA-256 must equal both `ANDROID_UPLOAD_CERT_SHA256` and the keystore alias, debug certificate refused;
- evidence file without secrets.

Changed in this branch: the script now also runs `verify_release_binary.sh` on the bundle (staging-device endpoints, Clerk key, API host, applicationId, debuggable, permissions) and records its result.

Known, left as is (owner or later decision):
- `staging` mode builds a release-signed bundle with `MOBILE_APP_ENV=production` pointing at the staging API with a `pk_test_` key. Fine for internal testing; such a bundle must never go to a public track, and nothing inside it says "staging" except the Clerk host. Keep staging AABs on the internal track only.
- `versionCode` comes from `pubspec.yaml` (`0.1.0+1`); Play rejects a repeated code. Bump the `+N` per upload.
- Kotlin `namespace` is still `com.example.star_kids_mobile`. Invisible to users and Play (the store id is `applicationId`); renaming moves `MainActivity`, so not worth it before release.
- A dirty working tree only warns (the iOS script refuses). Build from a clean, tagged commit.

## 3. Release binary verification (`verify_release_binary.sh`)
Runs on the built artifact, not on the source, so it catches a wrong define or build configuration.

| Check | Android | iOS |
|---|---|---|
| No `/auth/dev-login`, `/auth/staging-device/*`, staging signing prefix, stage-device channel, `kaspi`, `freedompay` in compiled Dart | yes | yes |
| No closed-iPhone staging key code in the native binary (`BB_STAGE_DEVICE_KEY`) | — | yes |
| Production: Clerk key is `pk_live_`, host not `*.accounts.dev`, no staging host / `:18443` / localhost, expected API URL present | yes | yes |
| App id | `kz.boombala.app`, not debuggable | bundle `kz.boombala.app` |
| Permissions / entitlements | fails on camera, mic, location, contacts, phone, SMS, storage, media, overlay, install packages, all-packages query, `AD_ID` | `aps-environment=production`, Sign in with Apple, no `get-task-allow`, signature verifies |
| Other | permission list printed | no `NSAllowsLocalNetworking` / arbitrary loads, Google return URL scheme, `PrivacyInfo.xcprivacy`, usage descriptions and `ITSAppUsesNonExemptEncryption` printed |

Feature flags are compile-time constants and leave no string to scan; the build scripts force them, and the verifier checks their observable effects (no staging endpoints, no payment-provider strings).

Calibration (this branch):
- iOS probe build (`--release --no-codesign`, production-shaped dummy defines, no Google iOS ID): no staging, dev-login or payment strings; the closed-iPhone staging origin constant is tree-shaken out of release AOT; Clerk host decoded; bundle id, ATS, privacy manifest ok; correctly FAILED on the missing Google return URL scheme (the probe had none).
- Negative test: the same app with a `pk_test_` development key, a staging-device endpoint, the staging origin and `NSAllowsLocalNetworking` injected: each one reported as FAIL.
- Android probe (`flutter build appbundle --release`, throwaway 2-day key in the scratch folder, same dummy defines): PASS. `uses-permission`: INTERNET, POST_NOTIFICATIONS, ACCESS_NETWORK_STATE, WAKE_LOCK, c2dm RECEIVE, DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION (Firebase), USE_CREDENTIALS, CREDENTIAL_MANAGER_SET_ORIGIN, USE_BIOMETRIC, USE_FINGERPRINT (credential-manager / Google sign-in libraries; normal permissions, no runtime prompt). None dangerous, no `AD_ID`.
- The Android manifest inside an `.aab` is protobuf, so the verifier dumps it with `aapt2` from the Android SDK build-tools (needed on the build machine; `ANDROID_HOME` is honoured).

Implementation note: Apple's `strings -a` reads only Mach-O sections; the verifier uses `strings -` (every byte) so nothing appended outside a section is missed.
