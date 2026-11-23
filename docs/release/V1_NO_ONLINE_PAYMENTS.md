# Boom Bala release V1: no online payments

Analyzed `main`: `6aee58608d5c1985c90de5fbc26fe2eeb9872dd4` (merge of PR #48, base of this branch).

## Decision
V1 ships without online payment. FreedomPay and Kaspi code, models and backend routes stay in the repository. Nothing was deleted.

## Backend (unchanged)
`ONLINE_PAYMENTS_ENABLED` defaults to `false` (`backend/app/core/config/settings.py:74`). `ensure_online_payments_enabled` (`mobile_payments/gate.py`) returns 503 `online_payments_disabled` before any reservation or provider call on every new-payment route: `/payments/quote`, `/payments/init`, `/payments/freedom/quote`, `/payments/freedom/init`, `/passes/freedom/quote`, `/passes/freedom/init`, plus the service-level checks. Existing `GET` status, ticket list, QR, provider callbacks and reconciliation stay available.
Verified: `python -m unittest app.tests.test_mobile_freedom_payments -k online_payments_disabled` passes (all six routes + retry).

## Mobile (this branch)
- `AppEnvironment.onlinePaymentsEnabled`: compile-time `MOBILE_ONLINE_PAYMENTS_ENABLED`, default `false`. Re-enable later with `--dart-define=MOBILE_ONLINE_PAYMENTS_ENABLED=true`.
- `TicketSales` (`features/tickets/presentation/ticket_sales.dart`) is the single switch. Off: "Купить билет / Купить ещё билет / Купить абонемент / Купить" become "Цены и касса" (Home hero, Home cards, Tickets, quick-actions sheet), pass purchase buttons are hidden, copy no longer promises "после оплаты".
- New read-only `ticket_prices_sheet.dart`: prices and notes from `GET /branches/{id}/tickets`, visit rules from `/branches/{id}/prices-rules`, address and hours from the selected branch, button to branch contacts. No seed fallback in production, no payment call.
- Issued tickets and passes stay visible and openable; QR comes only from the backend. Nothing creates a ticket client-side.

## Evidence
| Check | Result |
|---|---|
| `flutter analyze lib test` | clean |
| `flutter test` | 360 passed (7 new payments-off tests; existing purchase tests run with the flag forced on) |
| iOS release (no codesign) / Android release (throwaway key) | both built |
| Release binaries, UTF-8 and UTF-16 scan | 0 hits for dev-login, Dev-вход, issue_dev_login, loginWithDevCredential, MOBILE_DEV_LOGIN, 127.0.0.1:8100, Тестовый пакет, QA-0001, Купить билет, Купить абонемент, Оплатить, payments/freedom/init, payments/quote, passes/freedom. Controls present: `clerk/exchange`, `Цены и касса` |
| Simulator, debug, isolated backend | Home shows "Цены и касса" and the existing ticket; prices sheet shows API prices and rules; quick actions show "Цены и касса"; Tickets header shows "Цены и касса" |
| API log of that session | 0 requests matching payments / freedom / kaspi |

Scan note: Dart AOT stores non-ASCII strings as UTF-16, so Cyrillic negatives must be checked in UTF-16. The earlier PR #48 Cyrillic checks used UTF-8 only; ASCII checks (dev-login etc.) were valid, and the Cyrillic ones are re-verified here in both encodings.

## Existing working functions (real API)
Social sign-in (Clerk Google/Apple), session restore, profile, children, branch selection (`GET /branches`), branch details/contacts, birthday packages and real birthday requests, promotions, news, loyalty read, customer QR, issued tickets and passes with backend-signed QR, request history, notifications settings.

## Two centers: Boom Bala Almaty and StarKids Shymkent
- Model: `Branch` has `city`, `name`, `short_label`, address, phone, hours, hero/gallery; tickets, tariffs, rules, birthday packages, passes and promotions are branch-scoped by `branch_id`. A second center is data, not a second app: no multi-tenant refactor is needed for V1.
- There is no `brand` field. The app chrome (logo, mascot, "Boom Bala" strings, palette) is one brand for every branch.
- Discrepancy: `branch_seed_data.dart` (development fixtures only) describes **Boom Bala in Shymkent (Al-Farabi)**; your brief says Boom Bala is Almaty and StarKids is Shymkent. I did not change either. Production data comes only from the API.
- Not invented, needed from you for StarKids: legal and display name, brand assets, address, phone and WhatsApp, working hours, map link, ticket prices, tariffs and rules, birthday packages, contact links, whether StarKids has its own app brand.

## Findings
- BLOCKER: none found in scope.
- P0 (before production): real production configuration is not verifiable here: Clerk production key, Apple/Google sign-in, backend `APP_ENV=production`, `ONLINE_PAYMENTS_ENABLED=false` set explicitly on the server, production branch/content/ticket/package data.
- P1: StarKids branch data and brand decision (above). Rules/prices screen exists only as the sheet; there is no standalone tariffs page.
- P1: a payment-return deep link (`kz.boombala/payment_return`) is still handled by `PaymentReturnCoordinator` and would poll backend status if such a link ever arrived; harmless with payments off (no provider call), not gated.
- P1: pending items from the PR #48 review remain follow-ups (F3 route transitions under Reduce Motion, F4 quick-actions push, F5 tab timer after logout, F6 keychain timeout margin, F7 `NSAllowsLocalNetworking`).
- P1: Kazakh strings still need native review; the new copy was added in both languages.
- P2: a price of `0 ₸` from the API is shown as is.

## External conditions for production
Clerk production instance and keys; Apple Sign-In and Google OAuth configured for `kz.boombala.app`; production API URL and HTTPS; server env `APP_ENV=production`, `ONLINE_PAYMENTS_ENABLED=false`, no `DEV_LOGIN_ENABLED`; Firebase production files (already referenced) and APNs key; Android release keystore; App Store / Google Play listing, privacy policy and review accounts; production branch, price, rules, package and promotion data for each center; StarKids details above.

## Final V1 review fixes (second commit)
- `PaymentReturnCoordinator` is inert with payments off: a `starkids://payments/...` link makes no status request, emits no event and navigates nowhere; `start()` drops any stale pending payment id/kind from an older build. Issued tickets are listed from the backend and do not depend on it. (`paymentsEnabled` is injectable; default = `AppEnvironment.onlinePaymentsEnabled`.)
- `_openPassPurchase` returns early with payments off, so no code path opens pass checkout.
- Home children-error text no longer says "Билеты и покупка остаются доступны".
- Loyalty: Home card shows "Баланс: N" (not "доступно"), the Loyalty page states that online use of bonuses is unavailable; it is a read-only balance and history from the backend.
- Customer QR page says it is not a ticket and not proof of entry.

Entry-point audit (payments off): no route in `AppRoutes` reaches checkout; notification destinations contain no purchase target; the only callers of the purchase and pass sheets are `TicketSales.open` (off = prices sheet) and the guarded pass method. Release binaries contain none of the purchase UI strings or payment endpoint paths.

Negative API checks against the isolated backend (flag unset = false): `POST /payments/quote`, `/payments/init`, `/payments/freedom/quote`, `/payments/freedom/init`, `/passes/freedom/quote`, `/passes/freedom/init` all return 503 `online_payments_disabled`; unauthenticated returns 401; no new `mobile_payments` row was created (the single row is the synthetic QA seed); `GET /tickets` and `GET /me/qr` return 200.
