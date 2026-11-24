# Mobile/backend contract audit

Scope: every API path the Flutter app calls (`mobile_app/lib/**/data`) against the backend source at `main` `a444e32` (`/api/v1/mobile`). **Not evidence about the VPS**: no confirmed production or staging backend version was available, so compatibility with the deployed backend is UNVERIFIED. Local backend results prove the source contract only.

## Method
1. Extracted all path literals from app data layers (excluding `seed_*`/`mock_*`), 61 distinct, 9 of them app route names, not API paths.
2. Built the backend route table from the FastAPI app (59 mobile routes) and matched path and HTTP method.
3. Exercised the live local backend with short-lived tokens (TTL 1 min) to see 401 behaviour end to end.

## Results
| Check | Result |
|---|---|
| App API paths without a backend route | none (the two `{x}` suffixes are query strings: `/passes/plans?branchId=`, `/birthday-packages?...`) |
| HTTP method mismatches | none |
| Payment routes with online payments off | six POSTs return 503 `online_payments_disabled`; 401 without auth |
| Schema check | response DTO parsing is covered by unit tests; no live schema diff against the VPS was possible |

## Findings
| # | Severity | Finding | Evidence | Status |
|---|---|---|---|---|
| C1 | **Blocker (fixed in PR #51, not merged)** | Access token TTL is 30 min (`jwt_access_token_ttl_minutes`). Tickets, passes, loyalty, visits, birthday and contact requests used the stored token without refresh. After expiry the app showed "Сессия истекла. Войдите в аккаунт еще раз" and "Бонусы временно недоступны" although the session was valid; a birthday request would 401. | Reproduced with TTL=1 min: Home error cards plus 401 on `/tickets`, `/visits/*`, `/loyalty/*`, `/me/*`; refresh succeeded only for children and requests history. After the fix: `POST /auth/refresh 200` then `GET /tickets 200`. | PR #51 |
| C2 | P1 | Staging doc requires `MOBILE_PRIVACY_POLICY_URL` and an approved `MOBILE_PRIVACY_CONSENT_VERSION`; without them a release build **compiles but throws at launch** (`validateReleaseConfiguration`). Earlier "release builds" in PR #48/#49 evidence were compile checks only, not launch tests. | `app_environment.dart:183-245`, `main.dart:28` | open (needs Legal values) |
| C3 | P1 | A release build also needs `MOBILE_APP_ENV=production`, an HTTPS `MOBILE_API_BASE_URL`, `MOBILE_CLERK_PUBLISHABLE_KEY`, Google client IDs. Staging builds use `MOBILE_APP_ENV=production` plus the staging URL (see `docs/staging-deployment.md`). | same | documented in DEVICE_QA_MATRIX.md |
| C4 | P1 | Staging builds still point at the production Firebase project (`google-services.json`, `GoogleService-Info.plist`, project `boom-bala-production`), so staging devices register push tokens in the production Firebase project. | `firebase_options.dart` | owner decision |
| C5 | P2 | Repositories show generic "not available" text for 403/404/422/500; only 401 maps to a sign-in message. Acceptable for V1. | repository `_errorMessage` helpers | follow-up |
| C6 | P2 | Android manifest still registers `starkids://payments` intent filter; the handler is inert with payments off. | `AndroidManifest.xml:36-43` | cosmetic |

## Session restore
Verified in tests and on a simulator: cold start with a valid refresh token restores and refreshes; rotated tokens are never reused; logout and re-login races are serialized. Not verified: real Keychain/Keystore behaviour on devices, Clerk exchange with real Google/Apple accounts.

## What to do against staging once it is confirmed ready
Run `docs/release/DEVICE_QA_MATRIX.md` section "API contract smoke" with a staging test account. Do not run network tests before the owner confirms staging readiness.
