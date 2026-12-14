# Android Data Safety evidence sheet (candidate build, 2026-12-14)

This is an **evidence sheet, not the Play Console answers.** Every row says whether
it was observed on a running build, read from code, or **not yet observed**.
Where it is unknown, the declaration must not be submitted (legal package
BB-LEGAL-07: "if unknown, do not submit"). Nothing here claims "no data collected".

## 0. What was examined

| Item | Value |
|---|---|
| Code | `claude/mobile-public-release` 62ea599 + PR #62 (`68e009b`) + #73 (`8d6a68e`) + #70 (`0e1e9f4`) + #74 (`ac0627f`); conflict-free trial merge |
| Artifact (verification build, **not** the owner's signed AAB) | AAB `bb081969c9a738b33aac5ac44d157d4a956abb2176a0fa8a5b4e68e24bf04a81`, 65.0 MB, signed with a throwaway key; equivalent arm64 APK `2ad77c1e1f7299e880272b999c632bd5c736b2cd53c3d86ef26796e2e31a550c` used on the emulator |
| Build config | production mode, fake API host (never resolves), `pk_test_` Clerk key (the release script rightly refuses this for a real production build), Firebase/payments/WhatsApp-OTP/request-forms all `false` |
| Runtime | clean emulator, API 37 (Google Play image), app data cleared, no Google account of the user, no login |
| Raw evidence | `docs/release/evidence/2026-12-14/` (merged manifest, auth-gate screenshot, raw socket sample) |

**The real artifact must be re-run through this sheet.** The owner's production AAB
differs in the API host, the Clerk key and the signature; SDK set and manifest are
the same code, but the evidence for the store must carry the final AAB SHA-256.

## 1. SDKs and dependencies that can touch data

Resolved from `pubspec.lock` and the merged manifest.

| Component | Version | Why it is there | Data it can touch | State in V1 |
|---|---|---|---|---|
| `clerk_flutter` / `clerk_auth` | 0.0.15-beta / 0.0.18-beta (git-pinned) | Google/Apple sign-in token exchange | IP, device info, identifiers, email/name from provider, session | **initialised at app start** (see 3.1) |
| `google_sign_in` (+ Play Services auth) | 7.2.0 / 7.2.17 | Google sign-in | Google account identifiers, email, name | on user tap |
| `sign_in_with_apple` | 7.0.1 | iOS only | n/a on Android | unused on Android |
| `firebase_core` + `firebase_messaging` | 3.15.2 / 15.2.10 | Push (off in V1) | FID, FCM token, device info | **present in the binary; `FirebaseInitProvider` auto-initialises `FirebaseApp` at process start**; FCM auto-init disabled; Dart flag `MOBILE_FIREBASE_ENABLED=false` |
| `passkeys*` (via Clerk) | 2.17.4 / 2.13.0 | WebAuthn | `CREDENTIAL_MANAGER_SET_ORIGIN`, `USE_CREDENTIALS` manifest permissions | not exercised in V1 |
| `image_picker`, `image_cropper` | 1.2.3 / 8.1.0 | avatar | user-chosen photo | system photo picker (see 2) |
| `permission_handler` | 11.4.0 | runtime permission requests | none by itself | notification permission only |
| `flutter_secure_storage` | 10.3.4 | session tokens (Android Keystore) | tokens on device | on device only |
| `shared_preferences` | 2.5.5 | local settings | on device only | |
| `cached_network_image`, `http`, `url_launcher`, `package_info_plus`, `device_info_plus` | see lock | images, API, links, app/device info | image URLs, API calls | `grep` finds **no use** of `device_info_plus` or `package_info_plus` in `lib/`: no device or app-version values are read by app code |
| `google_fonts` | 6.3.3 | fonts | would contact fonts.gstatic.com at runtime if a weight is not bundled | assets are bundled; the app does **not** set `allowRuntimeFetching=false` (tests do), so a non-bundled weight would download at runtime. **Not observed in the sample below; needs a one-line hardening** (section 5) |
| Ads / analytics / crash reporting SDKs | none found | | | none in `pubspec.yaml` or the merged manifest (no AD_ID permission, no Analytics, no Crashlytics) |

## 2. Merged manifest (release)

Full file: `evidence/2026-12-14/merged-AndroidManifest.xml`.

- `uses-permission` (10): `INTERNET`, `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS`,
  `USE_BIOMETRIC`, `USE_FINGERPRINT`, `USE_CREDENTIALS`, `CREDENTIAL_MANAGER_SET_ORIGIN`,
  `WAKE_LOCK`, `com.google.android.c2dm.permission.RECEIVE`,
  `kz.boombala.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` (own, androidx).
- **Not present**: `CAMERA`, `READ_MEDIA_*`, `READ_EXTERNAL_STORAGE`, `ACCESS_*_LOCATION`,
  `READ_CONTACTS`, `RECORD_AUDIO`, `AD_ID`, `QUERY_ALL_PACKAGES`, `READ_PHONE_STATE`.
- Avatar uses the system photo picker (`photopicker_activity` meta-data), so no broad media permission.
- Exported components (must be exported): `MainActivity`; Play Services
  `RevocationBoundService`; Firebase Messaging receivers (`FlutterFirebaseMessagingReceiver`,
  `FirebaseInstanceIdReceiver`); AndroidX `ProfileInstallReceiver`. Nothing else exported.
- `allowBackup=false`, `fullBackupContent=false`, data-extraction rules exclude all
  domains from cloud backup and device transfer.
- `applicationId` `kz.boombala.app`, `targetSdk 36`, `minSdk 24`, not debuggable.
  Java package of the activity is still `com.example.star_kids_mobile` (cosmetic;
  `namespace`, not the application id).
- The permissions `POST_NOTIFICATIONS`, `WAKE_LOCK` and `c2dm.RECEIVE` come from the
  Firebase Messaging dependency and are declared even though push is off.
  Play will list them; the **runtime** notification permission must not be requested
  while push is off (to confirm in the on-device pass below).

## 3. Startup network traffic before sign-in

### 3.1 Observed: the Clerk SDK talks to the network at app start, before any notice or consent

Method: cleared app data, started the app cold, no tap, then polled the app's TCP/UDP
sockets on the device (`/proc/net/*` filtered by the app uid) every 250 ms for 60 s
(`evidence/.../cold-start-sockets-uid-raw.txt`; the screen at the end is the sign-in gate,
`cold-start-auth-gate.png`).

Result: the app opened **HTTPS (443) connections to exactly two addresses, 104.18.34.146 and
172.64.153.110**, and two DNS lookups. Both addresses are what the host encoded in the
Clerk publishable key resolves to (`dig`: CNAME to `worker.clerkprod-cloudflare.net`, same two
IPs). In the production build that host is the Clerk Frontend API of the production instance.
Nothing was tapped; the user had seen no consent screen.

Cause in code: `StarKidsBootstrapApp.build` wraps the whole app in `ClerkAuth(...)` whenever a
publishable key exists, so Clerk fetches its environment/client from the first frame.

Consequence for the declaration: a user who opens the app and never signs in already sends
IP address, device/app metadata and a Clerk client identifier to Clerk. This must be
declared (and it conflicts with the package's "notice before the first SDK call" for
BB-LEGAL-03 unless the privacy notice precedes install, which it does not).

Proposed fix (not implemented; behaviour change in the auth bootstrap, for Jarvis and the owner):
build `ClerkAuth` only after the user taps a social sign-in and has seen the disclosure,
or after an explicit consent step. The backend session is independent of Clerk
(`loginWithClerk` exchanges a Clerk token for the app session), so lazy creation is
feasible; users with the local phone/password path would then never contact Clerk.

### 3.2 Not seen in the sample (does not prove absence)

In the same 60 s window there were **no connections** to Google Fonts, Firebase
(installations, FCM) or Google Play services endpoints attributable to the app uid.
The polling interval can miss very short connections, and the fake API host does not
resolve, so any startup call to the app's own API is **not observed** (a real build must be
measured against a real staging API). `FirebaseInitProvider` is in the manifest;
whether it creates a Firebase installation (network) at process start with this
`google-services.json` was not seen in this sample. Re-measure on the final artifact with
packet capture on a device or a proxy that supports system-trust CA on a debuggable build.

## 4. Flow-by-flow table (to be completed on the final AAB)

| Flow | API paths (from code) | Data sent | Where | Observed? |
|---|---|---|---|---|
| Cold start, signed out | Clerk FAPI (3.1); app API only if it checks session | IP, device/app info | Clerk | **observed** (Clerk) |
| Google/Clerk sign-in | Google Play Services, Clerk FAPI, `/auth/...` exchange | account id, email, name, token | Google, Clerk, our backend | not observed (needs real Google account + owner config) |
| Local Auth V2 (phone + password) | `/auth/register`, `/auth/refresh`, `/auth/phone/...`, `/auth/reauth/password`, `/me/security`, `/me/sessions...` | phone number, password (only as a derived proof), consent version | our backend | verified in FL-UX-01 on backend e58838dc (real Flutter E2E), not as a network trace |
| Onboarding | `/onboarding/complete` | parent first name, children (name, date of birth, gender), consent version | our backend | code read |
| Profile / avatar | `/me`, `/profile`, `/me/avatar` | profile fields, user-picked photo | our backend / storage | code read; photo goes through the system picker |
| Child profiles | `/me/children`, `/me/children/{id}` | name, date of birth, gender | our backend | code read |
| Birthday lead | `/leads/birthday`, `/leads/contact`, `/birthdays` | contact name, phone, date, guests, comment, optional childId | our backend; CRM (no child name/DOB in the CRM payload, test `test_lead_crm_outbox.py:118`) | code read |
| Account deletion | `/me/account-deletion` | session + reauth proof | our backend | code read; erasure tests exist |
| Logout | `/auth/...` revoke, local token wipe | session id | our backend | code read |
| Push | `/me/notification-device`, FCM | FCM token | our backend, Google | OFF (flag); manifest still contains the SDK |
| Payments | `/passes/freedom/...` | | FreedomPay | OFF (flag, build script refuses `true`) |
| WhatsApp OTP | | | | OFF |

## 5. Hardening proposals found while collecting this (none merged)

1. **Lazy Clerk** (3.1). Biggest effect on the Data Safety answer and on consent ordering.
2. `GoogleFonts.config.allowRuntimeFetching = false` in `main()` (the tests already do it):
   guarantees no font download from Google at runtime. One line plus a test; safe because
   the needed weights are bundled (tests run offline with the same setting).
3. Decide whether to **remove Firebase** from the V1 binary (a build flavour without
   `google-services` and `firebase_*`): it would remove `FirebaseInitProvider`, three
   permissions and the Data Safety "device identifiers" doubt in one step. Otherwise the
   declaration has to describe Firebase as present and off.
4. Rename the Java package from `com.example.star_kids_mobile` (cosmetic).

## 6. Data Safety draft mapping (candidate answers, to be confirmed with the final artifact)

| Google category | Candidate | Basis | Open question |
|---|---|---|---|
| Personal info: name, email, phone, user IDs | Collected; required for an account; purpose Account management / App functionality | profile + sign-in | Is the Clerk/Google transfer "shared" or a service-provider exemption? Legal/Google definitions decide; do not assume |
| Personal info: other (date of birth, gender of children) | Collected while the child module is ON; **not collected with the module OFF only if the server and client are both off** | `CHILD_PROFILE_OPTIONAL_MODULE_PROPOSAL.md` | module switch not implemented yet |
| Photos | Collected if the user uploads an avatar; optional | `/me/avatar` | |
| App activity / app info and performance | Not observed. No analytics or crash SDK found | pubspec + manifest | server-side request logs are "collected" by the backend |
| Device or other IDs | Unknown until Firebase and Clerk behaviour is measured | 3.1, 3.2 | measure |
| Financial info | Not collected (payments OFF) | flag | purchase history rows exist server-side as future features |
| Location | Not collected (no permission, no SDK) | manifest | IP-derived location by Clerk/backend: legal to classify |
| Data encrypted in transit | Yes for the app API (https enforced in production config); Clerk and Google over TLS | `validateApiBaseUrl` | confirm with the final host |
| Account/data deletion | In-app deletion exists; web URL for deletion is a gate | `PRIVACY_AND_DELETION_REQUIREMENTS.md` | web page hosting, SLA |

This table is a worksheet for the owner and Legal. It is not the Console submission.
