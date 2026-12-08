# Boom Bala: credentials and external settings for public release

Code is ready to take these values; what remains is to create them, store them as secrets on the server (never in the repository or chat), and do runtime acceptance. Bundle id / package everywhere: **`kz.boombala.app`** (dev flavor `kz.boombala.app.dev` is for testing only).

Legend: **[owner]** owner's account action; **[secret]** server secret (VPS env); **[build]** build-time value (not secret unless noted).

## 1. Apple (paid Apple Developer Program, team id = the new team)

| What | Where | Used by |
|---|---|---|
| App ID `kz.boombala.app` with **Sign in with Apple** and **Push Notifications** capabilities | [owner] developer.apple.com → Identifiers | `ios/Runner/Runner.entitlements` (already declares both) |
| Sign in with Apple **key** (.p8) + Key ID | [owner] → Keys | `APPLE_PRIVATE_KEY`, `APPLE_KEY_ID` [secret] |
| Team ID | [owner] | `APPLE_TEAM_ID` [secret], `DEVELOPMENT_TEAM` [build] |
| Client ID for token exchange/revocation = `kz.boombala.app` | — | `APPLE_CLIENT_ID` [secret]. Also the `aud` the id_token verifier requires (H-01) |
| APNs key (.p8; may be the same key with APNs enabled) uploaded to **Firebase** project → Cloud Messaging → Apple app config | [owner] | iOS push via FCM |
| Distribution certificate + App Store provisioning profile for `kz.boombala.app` (Xcode automatic signing is fine) | [owner] | archive / TestFlight |
| App Store Connect app record; App Privacy answers; review **demo account**; Privacy Policy URL and account-deletion URL (hosted, public) | [owner] | review |
| Sign in with Apple in **Clerk**: Apple native/ID-token sign-in configured with the same Team ID / Key / bundle id | [owner] Clerk dashboard → SSO → Apple | `idTokenSignIn(provider: apple)` |

Already done in code: `PERMISSION_NOTIFICATIONS=1` (H-02), `aps-environment=production` for Release, Release refuses any bundle id other than `kz.boombala.app`.

**Open decision (owner): export compliance.** `ITSAppUsesNonExemptEncryption` is deliberately NOT set; App Store Connect asks on each upload until it is decided. Facts for the decision: the app's own code adds no cryptography beyond OS/SDK facilities (HTTPS via the OS and Dart `HttpClient`, Keychain/Secure Enclave via OS APIs, Firebase and Clerk SDKs over TLS; the Secure Enclave tester key exists only in the dev flavor). Whether that qualifies as exempt, and whether any filing (e.g. US self-classification, France) applies, is the owner's/legal determination; set the key only after it is made.

## 2. Google

| What | Where | Used by |
|---|---|---|
| OAuth **Web** client id (server client id for Clerk token exchange) | [owner] Google Cloud Console → Credentials | `MOBILE_GOOGLE_SERVER_CLIENT_ID` [build]; same client configured in Clerk Google SSO |
| OAuth **iOS** client id + reversed client id | [owner] | `MOBILE_GOOGLE_IOS_CLIENT_ID`, `MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID` [build] (URL scheme in Info.plist) |
| OAuth **Android** client for `kz.boombala.app` with SHA-1 of the **upload key** and of the **Play App Signing key** | [owner] | Google Sign-In on Android (without the Play key's SHA-1, sign-in fails only in the store build) |
| OAuth consent screen published (production), Privacy Policy URL | [owner] | — |
| Firebase project: Android app `kz.boombala.app` (`google-services.json`) and iOS app (`GoogleService-Info.plist`) — files exist in repo; verify they belong to the production project | [owner] | push |
| Firebase service account (FCM sender) | [owner] → JSON | `FCM_PROJECT_ID`, `FCM_CLIENT_EMAIL`, `FCM_PRIVATE_KEY` [secret] |
| Play Console: app, upload keystore | [owner] | `ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` (build machine secrets; `scripts/release/build_android_release.sh` verifies the signature) |
| Play: Data safety form, account-deletion URL, content rating, closed testing track | [owner] | review |

## 3. Clerk (production instance)

| What | Used by |
|---|---|
| Production instance on a custom domain; publishable key | `MOBILE_CLERK_PUBLISHABLE_KEY` [build] |
| Secret key | `CLERK_SECRET_KEY` [secret] (user lookup, identity deletion, unlink) |
| Issuer and JWKS URL of the production instance | `CLERK_ISSUER`, `CLERK_JWKS_URL` [secret] |
| Authorized parties (`azp`) | `CLERK_AUTHORIZED_PARTIES` [secret] |
| Google and Apple SSO connections with **native ID-token** sign-in enabled | dashboard |
| Session token must carry `fva` (first factor age) — default Clerk session tokens do | fresh re-auth for linking, unlink, phone change, deletion |
| **D4** (optional): account linking by verified email | dashboard; backend never merges by email regardless |

## 4. Meta / WhatsApp Cloud API (OTP)

| What | Used by |
|---|---|
| Meta Business account (verified), WhatsApp Business Account, registered business phone number | [owner] |
| Phone number id | `WHATSAPP_CLOUD_PHONE_NUMBER_ID` [secret] |
| **System user** permanent access token with `whatsapp_business_messaging` | `WHATSAPP_CLOUD_ACCESS_TOKEN` [secret] |
| Graph API version chosen by owner (e.g. `v23.0`) | `WHATSAPP_CLOUD_API_VERSION` |
| Approved **authentication** template (copy-code button), in `ru` and `kk` | `WHATSAPP_OTP_TEMPLATE_NAME`, `WHATSAPP_OTP_TEMPLATE_LANG_RU/KK` |
| Dedicated random HMAC key (≥32 bytes, not the JWT key) | `WHATSAPP_OTP_HMAC_KEY` [secret] |
| Payment method on the WABA (authentication conversations are paid) | [owner] |
| Switches: `WHATSAPP_OTP_ENABLED` (server) + `MOBILE_WHATSAPP_OTP_ENABLED` (build; the Android release script currently pins `false`) | only after acceptance |
| `WHATSAPP_OTP_REGISTRATION_ENABLED=false` (phone-only registration not allowed), `WHATSAPP_OTP_LINKED_ACCOUNT_SIGN_IN=false` until an independent security acceptance | fixed |

## 5. FreedomPay (online payments — currently off: `MOBILE_ONLINE_PAYMENTS_ENABLED=false`)

| What | Used by |
|---|---|
| Merchant id, secret key (production) | `FREEDOMPAY_MERCHANT_ID`, `FREEDOMPAY_SECRET_KEY` [secret] |
| Result (callback), success, failure URLs on the production API domain; callback reachable from FreedomPay IPs | `FREEDOMPAY_RESULT_URL`, `FREEDOMPAY_SUCCESS_URL`, `FREEDOMPAY_FAILURE_URL` |
| `FREEDOMPAY_TESTING_MODE=false`, `FREEDOMPAY_MOCK_MODE=false` in production (startup guard enforces) | — |
| Merchant contract, fiscalisation (ОФД / check printing) per FreedomPay terms | [owner] |

## 6. Other production values

- `PRIVACY_CONSENT_ACCEPTED_VERSIONS` and `MOBILE_PRIVACY_CONSENT_VERSION`: the legally approved consent version (the staging test version must not be used). `MOBILE_PRIVACY_POLICY_URL`: public policy page.
- `MOBILE_API_BASE_URL`: public production API origin (HTTPS).
- Kazakh copy: native review before release (no machine translation).

## 7. Runtime acceptance after credentials (no new development expected)

1. Google sign-in, Apple sign-in (first and repeat sign-in without email), linking Google↔Apple, conflict `409`, unlink with last-method guard.
2. Account deletion with Apple: code revoked (`appleRevocation=revoked`) on a real Apple ID; scheduled case.
3. Push: system notification delivered with marketing off; campaign delivered only after marketing opt-in.
4. WhatsApp OTP (when enabled): link phone, phone change, re-auth for deletion.
5. Store builds: Android AAB signed by upload key; iOS archive with production push and Sign in with Apple.

Gap noted: there is no scripted iOS App Store archive (only `scripts/release/ios_dev_device.sh` for the dev flavor); archive via Xcode or add a script once the paid team exists.
