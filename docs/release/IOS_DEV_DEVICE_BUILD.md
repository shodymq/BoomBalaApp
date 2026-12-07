# iOS dev build on a physical iPhone (free Personal Team)

Branch `claude/ios-dev-device-build`, based on the frozen RC `811f465` (which is not modified).
Purpose: install Boom Bala on the owner's iPhone straight from Xcode, without TestFlight or the App Store, talking to the private staging API.

## What the dev flavor is
| | Production (`Runner` scheme: Debug/Profile/Release) | Dev (`dev` scheme: Debug-dev/Profile-dev/Release-dev) |
|---|---|---|
| Bundle id | `kz.boombala.app` | `kz.boombala.app.dev` |
| Entitlements | `Runner.entitlements` (push, Sign in with Apple) | `RunnerDev.entitlements` (empty) |
| Signing | paid Apple team (not set up yet) | free Personal Team, automatic |
| Guard | `Validate production identity` requires `kz.boombala.app` for Release/Profile | `validate_google_config.sh` refuses the production bundle id, any other entitlements file, and a signed build without the reversed Google client id |

Production build settings and build phases are unchanged (checked by dumping every Debug/Profile/Release setting of the project and both targets before and after).

## Personal Team limits
- No Push Notifications, no Sign in with Apple, no App Groups/Associated Domains. The dev build hides the Apple button (`MOBILE_APPLE_SIGN_IN_ENABLED=false`) and keeps Firebase off.
- The provisioning profile expires after **7 days**: the app stops opening and must be rebuilt and reinstalled.
- At most 3 apps per device and 10 new App IDs per 7 days on a free team.
- The iPhone needs **Developer Mode** (Settings > Privacy & Security > Developer Mode, restart) and, on first launch, trust of the developer certificate (Settings > General > VPN & Device Management).

## Why Profile mode
A Debug (JIT) Flutter build on iOS only starts while attached to Xcode/flutter. Profile is AOT: it launches from the home screen with the Mac unplugged, its timings are close to release, and it still allows `flutter attach` for DevTools. Release mode would require `MOBILE_APP_ENV=production`, which a staging build must not claim.

## Owner setup (once)
1. Xcode > Settings > Accounts > add your Apple ID. A "Personal Team" appears; its Team ID is `DEVELOPMENT_TEAM`.
2. iPhone: connect by USB, unlock, tap "Trust", enable Developer Mode.
3. Google Cloud (same project as the Clerk Development instance): create an OAuth client of type **iOS** with bundle id `kz.boombala.app.dev`. Keep the existing Web client.
4. Clerk Development instance: Google connection uses custom credentials with that Web client; add the new iOS client ID to the allowed client IDs for native sign-in. If Clerk asks for a native iOS app, register `<TeamID>.kz.boombala.app.dev`.
5. From Jarvis: the HTTPS staging mobile API URL and, if it is private, the VPN profile **for the iPhone** too (the phone does not use the Mac's network).

## Build, install, launch
Export the values in your own shell (not in chat, not in files in the repo), then:
```bash
scripts/release/ios_dev_device.sh
```
The script refuses the production API host, `pk_live_` keys and placeholder URLs; forces payments, live request intake, push, dev login, Apple sign-in, WhatsApp OTP and mock data off; verifies the built bundle id, the Google return URL scheme and that no push/Apple entitlement is signed in; then installs and launches via `devicectl`.

## Device QA (after install)
Unplug the phone, then: cold start from the home screen, Google sign-in and return, onboarding/consent, profile, children add/edit/delete, branches/prices/menu/packages/promotions/news, kill and relaunch (session kept), logout. Timings: cold start to first frame and to Home content (screen recording, 5 runs, median/max); per-endpoint p50/p95 from the phone's network (`flutter attach` + DevTools Network). See `DEVICE_QA_MATRIX.md` for the full matrix.
