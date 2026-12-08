# Online payments: what is left once FreedomPay credentials arrive

Reviewed at `e38cb92` (read-only; the payment system was not changed). V1 ships with payments off (`V1_NO_ONLINE_PAYMENTS.md`).

## What already exists (do not rewrite)
| Step | Implementation |
|---|---|
| Kill switch | Server `ONLINE_PAYMENTS_ENABLED` (default false, `gate.py` → 503 on every new-payment route); app `MOBILE_ONLINE_PAYMENTS_ENABLED` (default false, `TicketSales` single switch) |
| Quote | `/payments/quote`, `/payments/freedom/quote`, `/passes/freedom/quote`; loyalty bonus spending in `_calculate_quote` |
| Init | `/payments/init`, `/payments/freedom/init`, `/passes/freedom/init`; idempotency key checked per payment type; ticket/pass reservation with `expires_at` = now + 30 min; zero-cash payments complete without the provider |
| Provider call | `FreedomPayClient.init_payment` (signed `init_payment.php`, XML response), mock mode for tests only |
| Callback | `POST /payments/freedom/result`: signature check (`signing.py`), unknown order → rejected, amount check, success/failure processed atomically, duplicate callbacks idempotent; success on a payment that is no longer pending → `rejected` when `pg_can_reject` allows, otherwise recorded as `reconciliation_required` |
| Fulfilment | Tickets or pass issued on success, reservation captured, loyalty settled; failure/expiry releases the reservation |
| Expiry and retry | `scripts/expire_mobile_payments.py` (expires stale pending payments, retries paid loyalty settlement) with `deploy/systemd/boom-bala-expire-mobile-payments.timer` every minute |
| Status and return | `GET /payments/{id}`; app `PaymentReturnCoordinator` polls status after the `starkids://payments/...` return link (inert while payments are off) |
| Staff view | `GET /admin/reconciliation` lists rejected and `reconciliation_required` callbacks |
| Config guard | `validation.py` refuses partial FreedomPay settings, mock mode, and `FREEDOMPAY_TESTING_MODE` in production |

## Remaining technical work, in order
1. **Configuration only (Jarvis, no code):** `FREEDOMPAY_MERCHANT_ID`, `FREEDOMPAY_SECRET_KEY` in the server secret store; `FREEDOMPAY_RESULT_URL` = public `https://…/api/v1/payments/freedom/result`; `FREEDOMPAY_SUCCESS_URL` / `FAILURE_URL` = the HTTPS return pages that hand back to `starkids://payments/...`; `PAYMENT_PROVIDER=freedompay`; the expiry timer enabled. Register the result URL in the FreedomPay merchant cabinet.
2. **Sandbox acceptance on staging** with `FREEDOMPAY_TESTING_MODE=true`: success, decline, user cancels, callback arrives twice, callback after the 30-min expiry, amount mismatch, and a pass purchase. Check each in `/admin/reconciliation` and in the issued tickets list.
3. **Payment lifetime (small code change, needs its own review):** the init request sends no `pg_lifetime`, so FreedomPay's own default lifetime applies while the local reservation expires after 30 min. A user can still pay after local expiry; it is caught by the `pg_can_reject` / `reconciliation_required` path, but sending `pg_lifetime` equal to the reservation TTL closes the gap at the source.
4. **Refunds: not implemented.** There is no refund or cancel call to FreedomPay and no admin action for it. A `reconciliation_required` payment (money taken, nothing issued) is refunded by staff in the FreedomPay cabinet. Decide whether that manual process is acceptable for launch; if not, a refund endpoint is new work.
5. **Fiscal receipts:** the init request has no receipt / OFD fields. Confirm with the accountant whether FreedomPay's own fiscalisation is switched on for the merchant, or whether the business issues receipts another way. Legal requirement, not a code default.
6. **Return pages:** `FREEDOMPAY_SUCCESS_URL` / `FAILURE_URL` must be real HTTPS pages (site or backend) that open the app link; the site is out of this scope, so someone must own them.
7. **Pass description text:** pass payments reuse the ticket init builder, so the bank page says "Boom Bala tickets: {branch}" for a pass. Cosmetic; fix with item 3 if touched.
8. **App switch:** a store build with `MOBILE_ONLINE_PAYMENTS_ENABLED=true`. Both build scripts currently refuse it on purpose; lifting that is a deliberate one-line change in each script after steps 1–5 are accepted, plus store metadata (App Store: payments for physical services in-app via an external processor are allowed; review notes must say so).
9. **Kaspi:** a second provider path exists (`PAYMENT_PROVIDER=kaspi`, `/payments/kaspi` with source-IP checks). Out of scope unless Kaspi is chosen; FreedomPay and Kaspi are not active at the same time.

Owner decisions before any of this: items 4 and 5, and who owns item 6.
