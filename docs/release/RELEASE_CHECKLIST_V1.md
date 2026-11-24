# Release checklist V1 (no online payments)

State: PR #48 and #49 merged. `main` = `7d9249abef89e12b6a4586ed9bd55a1b1039cc6a` (includes `fcac684`).
**Merge is not permission to deploy or publish.** Nothing below is done unless it says PASS with evidence.

## Gate 1: TECHNICAL MERGE: PASS
| Item | Evidence |
|---|---|
| PR #49 head was exactly `fcac684`, clean, mergeable | checked immediately before merge |
| CI (`mobile`, `backend`, `admin`) green on `fcac684` | run 45210930933 |
| Analyze, 365 tests, iOS and Android release builds, UTF-8/UTF-16 binary scan | docs/release/V1_NO_ONLINE_PAYMENTS.md |
| Payments off: UI, deep links, six backend routes (503) | same doc |

## Gate 2: STAGING QA: NOT READY (UNVERIFIED)
Rules: realistic **synthetic** data and **separate test accounts** only. No production customer data is copied to staging, ever.
- [ ] Staging backend deployed with `APP_ENV=staging`, `ONLINE_PAYMENTS_ENABLED=false`, no `DEV_LOGIN_ENABLED`, no mock OTP/payment flags.
- [ ] Staging seed: at least two branches (Boom Bala, StarKids), ticket items and notes, rules, birthday packages, promotions, news, test children, a few issued tickets created through the real issue path.
- [ ] Test Google and Apple accounts (not staff or customer accounts).
- [ ] Release-mode builds pointed at staging (not simulator debug, no dev-login).
- [ ] Real iOS device and real Android device: Google sign-in, Apple sign-in (iOS), kill app and restore session, logout, re-login.
- [ ] Profile, add/edit children, branch switch, prices and rules, birthday request end to end (visible to staff), promotions, news.
- [ ] Existing ticket and its QR; customer QR shown as not-a-ticket.
- [ ] Old `starkids://payments/...` link on device: no request, no message.
- [ ] Negative API run against staging: six payment POSTs return 503 `online_payments_disabled`.
- [ ] If the app is used for entry: staff redemption (`/tickets/redeem`, `/tickets/redeem-manual`, admin `TicketScannerPage`) with a real staging ticket and a staff test account. The mobile app has no scanner.

## Gate 3: PRODUCTION RELEASE: NOT READY (UNVERIFIED)
- [ ] Read the real production environment: `APP_ENV=production`, `ONLINE_PAYMENTS_ENABLED=false` set explicitly, `FREEDOMPAY_MOCK_MODE=false`, `OTP_MOCK_MODE=false`, `DEV_LOGIN_ENABLED=false` (startup validation also rejects these in production).
- [ ] Clerk production instance and keys; Google OAuth and Apple Sign-In for `kz.boombala.app`; production API URL over HTTPS.
- [ ] Firebase production files and APNs key; Android release keystore (not the throwaway one).
- [ ] Production data for each centre. StarKids: legal and display name, brand assets, address, phone and WhatsApp, hours, map link, prices, tariffs, rules, packages, contact links, and whether it needs its own app brand. The dev seed lists Boom Bala in Shymkent while the brief says Almaty; resolve in production data, not in code.
- [ ] Store listings, privacy policy, review accounts, age rating.
- [ ] Release owner's explicit GO.

## Known follow-ups (not blockers)
F3 route transitions ignore Reduce Motion; F4 quick-actions push; F5 tab timer after logout; F6 keychain timeout margin; F7 `NSAllowsLocalNetworking`; Kazakh native review; standalone prices page; a `0 ₸` API price is shown as is.

## Re-enabling payments later
Needs its own plan: `MOBILE_ONLINE_PAYMENTS_ENABLED=true` in the app, `ONLINE_PAYMENTS_ENABLED=true` on the server, provider contract and credentials, staging with provider test mode, a separate review. Do not combine with a V1 release.
