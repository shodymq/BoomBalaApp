# Enabling birthday (and contact) request forms in Android V1

Goal: birthday requests work in V1 without any payment. The flow already
exists and was tested on a device against a local backend
(`ANDROID_E2E_2026-12-09.md`, scenario 8). It stays off until the backend side
is accepted, so that no lead is stored without a manager being told.

## The two switches

| Switch | Where | Default | Effect |
| --- | --- | --- | --- |
| `MOBILE_LEAD_INTAKE_ENABLED` | backend env (Jarvis) | off in staging/production | `/leads/birthday` and `/leads/contact` accept requests; otherwise `503 lead_intake_disabled` |
| `MOBILE_REQUEST_FORMS_ENABLED` | app build define | `false` | shows the forms: Birthdays "Оставить заявку", home quick actions, contacts, promotions, "Менеджеру" |

The app flag only shows or hides the forms; **the backend switch is the
control**. Order: backend first, app second. If the app ships with forms on
while the backend switch is off, the parent sees "Онлайн-заявки пока не
принимаются. Позвоните…" (not a pointless "try again"). With the app flag
off, the forms are replaced by an "unavailable" notice with branch contacts
(`request_page_test`: "shows an unavailable notice and no form when request
forms are off").

The flag covers exactly two lead types, `birthday` and `contact`. Both go
through the same outbox → CRM delivery; there is no payment and no booking
write in either.

## Acceptance before enabling (backend, Jarvis / owner)

Contract: `BIRTHDAY_REQUEST_TO_CRM.md`.

1. The CRM receiver is deployed with signature, timestamp, idempotency and
   tombstone handling.
2. Production backend: `CRM_LEAD_WEBHOOK_URL` (https) and
   `CRM_LEAD_WEBHOOK_SECRET` (32+ chars) set;
   `python -m scripts.dispatch_lead_outbox --check-config` exits 0.
3. The outbox timers are running: `boom-bala-lead-outbox.timer` and the health timer.
4. Redis configured (rate limit; without it the endpoint answers 503).
5. On staging: one birthday request and one contact request from a test
   build reach a manager in the CRM. Account deletion sends `redacted` and
   the CRM card is anonymized.
6. Then `MOBILE_LEAD_INTAKE_ENABLED=true` in production, and one smoke request
   from staff (with a synthetic name) reaches a manager. `--status` shows no
   `dead` or `stuck` rows.

Record the acceptance reference (ticket, PR or date and who accepted).

## Build with forms on

```bash
export MOBILE_REQUEST_FORMS_ENABLED=true
export LEAD_INTAKE_ACCEPTANCE_REF="<ticket/PR/date of the acceptance above>"
scripts/release/build_android_release.sh production
```

The script refuses `MOBILE_REQUEST_FORMS_ENABLED=true` without
`LEAD_INTAKE_ACCEPTANCE_REF` and writes the reference into the release
evidence file. Online payments, WhatsApp OTP and dev login stay forced off.

## Device check of the closed-testing build

1. Праздники → Оставить заявку → submit with the default branch → "Заявка
   принята" with a request number.
2. Profile → Мои заявки shows it.
3. A manager sees it in the CRM.
4. With the backend switch temporarily off on staging: the form shows the
   "позвоните" message, and nothing is stored.

## Rollback

Set `MOBILE_LEAD_INTAKE_ENABLED=false` on the backend (immediate, no app
update): forms then answer with the "позвоните" message. Hiding the forms
needs a new build with `MOBILE_REQUEST_FORMS_ENABLED=false`.
