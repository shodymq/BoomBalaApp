# Real-device QA matrix and staging build commands

Run only after the owner confirms staging is ready. Use synthetic data and dedicated test accounts. Never copy production customers into staging.
Devices: at least one physical iPhone (current iOS and one older supported version) and two Android phones (Android 13+ with POST_NOTIFICATIONS, and one older).

## Preconditions
- [ ] Staging URL answers `GET /healthz` 200; server env confirmed: `APP_ENV=staging`, `DEV_LOGIN_ENABLED=false`, `OTP_MOCK_MODE=false`, `ONLINE_PAYMENTS_ENABLED=false`.
- [ ] `POST /auth/dev-login` returns 404 on staging (route absent).
- [ ] Synthetic seed loaded; two branches; test children; tickets issued through the real path.
- [ ] Test Google and Apple accounts; Clerk instance that matches the build.

## Build and install (staging)
Required defines (a release build **throws at launch** without them). Firebase/push is OFF unless `MOBILE_FIREBASE_ENABLED=true` (committed Firebase files = production project); `RELEASE_BUILD_RUN.md` supersedes this block:
```bash
export API=https://api-staging.boombala.kz/api/v1/mobile
export DEFS="--dart-define=MOBILE_APP_ENV=production \
 --dart-define=MOBILE_API_BASE_URL=$API \
 --dart-define=MOBILE_PRIVACY_POLICY_URL=$PRIVACY_URL \
 --dart-define=MOBILE_PRIVACY_CONSENT_VERSION=$CONSENT_VERSION \
 --dart-define=MOBILE_CLERK_PUBLISHABLE_KEY=$CLERK_KEY \
 --dart-define=MOBILE_GOOGLE_SERVER_CLIENT_ID=$GOOGLE_SERVER_ID \
 --dart-define=MOBILE_GOOGLE_IOS_CLIENT_ID=$GOOGLE_IOS_ID \
 --dart-define=MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID=$GOOGLE_IOS_REVERSED"
```
Android (upload keystore via `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`):
```bash
cd mobile_app
flutter build apk --release $DEFS
adb install -r build/app/outputs/flutter-apk/app-release.apk
flutter build appbundle --release $DEFS   # for Play Internal Testing
```
iOS (needs the Apple team; the Google reversed client id must also be set in the Xcode build setting `GOOGLE_IOS_REVERSED_CLIENT_ID`, dart-define alone does not reach Info.plist):
```bash
cd mobile_app
flutter build ipa --release $DEFS --export-method ad-hoc    # device install
xcrun devicectl device install app --device <UDID> build/ios/ipa/*.ipa
flutter build ipa --release $DEFS                            # App Store / TestFlight upload
```
Staging builds also use the production Firebase project (CONTRACT_AUDIT C4): send test pushes only.

## API contract smoke (staging, test account)
`/auth/clerk/exchange`, `/auth/current-user`, `/auth/refresh`, `/me`, `/me/children`, `/me/qr`, `/branches`, `/branches/{id}/tickets`, `/branches/{id}/prices-rules`, `/birthday-packages`, `/leads/birthday`, `/promotions`, `/news`, `/tickets`, `/loyalty/account`; six payment POSTs return 503 `online_payments_disabled`.

## Matrix
| # | Area | Steps | Expected | iOS | Android |
|---|---|---|---|---|---|
| 1 | Install/launch | clean install, first launch | splash, auth gate, no crash, no dev-login button | | |
| 2 | Google sign-in | tap Google, pick test account | lands in onboarding or Home | | |
| 3 | Apple sign-in | tap Apple (iOS) | same | | n/a |
| 4 | Onboarding | consent + profile | saved, shows in staff tools | | |
| 5 | Restore | force-quit, relaunch x3 | straight to Home, no login | | |
| 6 | Restore after reboot | reboot device, launch | still signed in | | |
| 7 | Token expiry | keep app open > 30 min (or staging TTL short), open Tickets, submit request | silent refresh, no "session expired" (needs PR #51) | | |
| 8 | Refresh token expiry/revoked | revoke session server-side, open app | controlled sign-in screen, no crash loop | | |
| 9 | Logout | profile, log out, relaunch | auth screen; old data gone | | |
| 10 | Account switch | log out, sign in with another account | no data of the first account | | |
| 11 | Profile/children | add, edit, delete a child; avatar upload | persisted after relaunch | | |
| 12 | Branch | switch branch | tickets/prices/packages follow branch | | |
| 13 | Prices and box office | open "Цены и касса" | API prices and rules, address, no buy/pay | | |
| 14 | Tickets | open issued ticket | backend-signed QR renders | | |
| 15 | Customer QR | open "Мой QR" | refreshes before expiry; text says not a ticket | | |
| 16 | Birthday request | submit with and without package | success screen after backend OK; visible to staff | | |
| 17 | Requests history | open | new request listed | | |
| 18 | Promotions, news | open details | loads, images ok | | |
| 19 | Loyalty | open | read-only balance and history | | |
| 20 | No checkout | search every screen; try old `starkids://payments/success` | no buy/pay entry; link ignored, 0 payment calls | | |
| 21 | Push | allow notifications; send test push | received; tap opens correct screen | | |
| 22 | Push denied | deny | app works, setting shows off | | |
| 23 | RU/KK | switch language | no clipped text; KK pending native review | | |
| 24 | Text size | largest accessibility size | no overflow, CTA reachable above keyboard | | |
| 25 | Dark mode | system dark | readable | | |
| 26 | Keyboard | request form with software keyboard | submit visible, values kept | | |
| 27 | Rotation/small phone | landscape (iOS allows), 320 pt device | usable | | |
| 28 | Staff entry (if app used for entry) | staff scans ticket QR in admin scanner | redeemed once, second scan refused | | |

## Network failure matrix
| Condition | How | Expected |
|---|---|---|
| Airplane mode on cold start with a stored session | toggle before launch | app opens signed in with controlled error cards and Retry; no logout |
| Airplane mode mid-use | toggle on Home | Retry works after reconnect; stored session intact |
| Slow network (Network Link Conditioner / throttling) | 3G profile | spinners then data; 10 s API timeout shows error, no hang |
| API 5xx / unreachable | block staging host | controlled errors; session not cleared |
| Session expired while offline | expire token, stay offline | no logout; refresh on reconnect |
| Refresh endpoint 401 | revoke | one sign-in screen, no loop |
| Backgrounded > token TTL | background 40 min | resume refreshes silently |
| Secure storage unavailable | n/a on device; covered by tests | no false success |

Record: device model, OS, build number, time, result, screenshots for failures.
