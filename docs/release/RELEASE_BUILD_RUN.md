# Release-mode build and launch check

## What was and was not possible here
- A true `--release` run needs a physical device (iOS simulators and this machine's Android setup cannot run release/AOT apps: no Android emulator binary, no devices connected). **A real release-mode launch on a device is UNVERIFIED.**
- What was executed instead: the iOS simulator in debug mode with the exact production-style defines (`MOBILE_APP_ENV=production`, HTTPS API URL, privacy URL and consent version, Clerk key, Google ids). In that configuration `AppEnvironment.validateReleaseConfiguration()` runs the same checks as a release build (it treats `production` as release for API URL, privacy and Clerk/Google ids), so startup errors would appear.

## Results (iOS simulator, commit of this PR)
| Case | Result |
|---|---|
| All required defines present, API host unreachable | App starts, passes startup validation, shows controlled error cards ("Не удалось загрузить билеты", "Бонусы временно недоступны"), "Цены и касса", no crash; branch shows the neutral "Boom Bala" placeholder (no fixture address) |
| `MOBILE_PRIVACY_POLICY_URL` / consent version missing | `Unhandled Exception: Bad state: MOBILE_PRIVACY_POLICY_URL must be an explicit HTTPS URL in production.` and the app stays on the violet launch screen forever (blank). Fail-closed but unfriendly: a misconfigured store build would look broken, so never ship without running this check |
| Firebase | Not initialised unless `MOBILE_FIREBASE_ENABLED=true` (see below) |

Side finding: after reinstalling the app on the simulator the previous session was still restored. iOS Keychain items survive app deletion, so a reinstalled app can open signed in. Apple behaviour; decide whether the first launch after install should clear the Keychain (P2).

## Firebase and staging
The committed `google-services.json` / `GoogleService-Info.plist` / `firebase_options.dart` are the **production** Firebase project. This PR makes Firebase opt-in: `--dart-define=MOBILE_FIREBASE_ENABLED=true` is required for push; the default is off, so a staging build (flag omitted) never registers push tokens in production Firebase. The production build recipe must pass `MOBILE_FIREBASE_ENABLED=true`. To test push on staging the owner must create a staging Firebase project and provide its client files (or flavors); until then staging has no push.

## Build commands (supersede the defines in DEVICE_QA_MATRIX.md)
```bash
export API=https://api-staging.boombala.kz/api/v1/mobile     # staging; production URL for the store build
export DEFS="--dart-define=MOBILE_APP_ENV=production \
 --dart-define=MOBILE_API_BASE_URL=$API \
 --dart-define=MOBILE_PRIVACY_POLICY_URL=$PRIVACY_URL \
 --dart-define=MOBILE_PRIVACY_CONSENT_VERSION=$CONSENT_VERSION \
 --dart-define=MOBILE_CLERK_PUBLISHABLE_KEY=$CLERK_KEY \
 --dart-define=MOBILE_GOOGLE_SERVER_CLIENT_ID=$GOOGLE_SERVER_ID \
 --dart-define=MOBILE_GOOGLE_IOS_CLIENT_ID=$GOOGLE_IOS_ID \
 --dart-define=MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID=$GOOGLE_IOS_REVERSED"
# store/production build only:
export DEFS="$DEFS --dart-define=MOBILE_FIREBASE_ENABLED=true"
```
Preflight before any device test (catches the blank-screen case without a device): build a simulator debug build with the same `$DEFS` and confirm the app reaches the auth gate or Home:
```bash
cd mobile_app && flutter build ios --simulator --debug $DEFS
xcrun simctl install booted build/ios/iphonesimulator/Runner.app && xcrun simctl launch booted kz.boombala.app
xcrun simctl spawn booted log show --last 30s --predicate 'process == "Runner"' --style compact | grep -i "StateError\|Bad state"   # must print nothing
```
Then run `flutter build ipa --release $DEFS` / `flutter build appbundle --release $DEFS` and install on a physical device for the real release-mode launch (matrix in DEVICE_QA_MATRIX.md).

Also required for iOS Google sign-in: set the Xcode build setting `GOOGLE_IOS_REVERSED_CLIENT_ID` (a dart-define does not reach Info.plist).
