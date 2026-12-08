# WhatsApp OTP: what the owner must configure

Nothing here is needed for the December Google release. Until all of it is done and tested, leave `WHATSAPP_OTP_ENABLED` unset (false) and build the app without `MOBILE_WHATSAPP_OTP_ENABLED`.

## A. Meta (you)
1. Meta Business portfolio, WhatsApp Business Account, and the Mononyxx number registered as a WhatsApp Business phone number in WhatsApp Manager. Keep it dedicated to this app (a number in use by a personal WhatsApp must be migrated first).
2. In WhatsApp Manager create an **Authentication** message template (category AUTHENTICATION, "copy code" button) in Russian (`ru`) and Kazakh (`kk`) under the same template name. Kazakh wording by a native speaker. Wait for approval; Meta enforces the fixed authentication layout and may reject custom text.
3. Create a **System User** with permanent access to the WhatsApp Business Account and generate a token with `whatsapp_business_messaging` (and `whatsapp_business_management`). Keep it secret.
4. Note: Phone number ID (not the phone number), template name, and the Graph API version you want to pin (pick a currently supported one from Meta's changelog).
5. Check pricing for authentication messages to Kazakhstan and set a payment method; decide the daily budget, then set the caps below accordingly.

## B. Server environment (infrastructure owner; secrets never in chat or git)
```
WHATSAPP_OTP_ENABLED=true
WHATSAPP_OTP_PROVIDER=meta
WHATSAPP_CLOUD_API_VERSION=<pinned version>
WHATSAPP_CLOUD_PHONE_NUMBER_ID=<id>
WHATSAPP_CLOUD_ACCESS_TOKEN=<system user token>
WHATSAPP_OTP_TEMPLATE_NAME=<approved template name>
WHATSAPP_OTP_HMAC_KEY=<new random 48+ chars; not JWT_SECRET_KEY>
WHATSAPP_OTP_GLOBAL_CAP_HOUR=60          # tune to budget
WHATSAPP_OTP_GLOBAL_CAP_DAY=300
WHATSAPP_OTP_LIMIT_PER_PHONE_HOUR=3
WHATSAPP_OTP_LIMIT_PER_IP_HOUR=10
REDIS_URL=<required>
```
Startup refuses to run with the feature enabled and any of these missing, or with the console provider in staging/production.

## C. Privacy consent (Legal + owner) - needed regardless of WhatsApp
```
PRIVACY_CONSENT_ACCEPTED_VERSIONS=<the approved policy version string(s), comma separated>
```
It must equal what the app is built with (`MOBILE_PRIVACY_CONSENT_VERSION`). Staging and production **fail to start** while this is empty or a placeholder, so set it in the same deployment that ships this change. Do not use a made-up string: it is stored in each customer's consent record.

## D. App build
`--dart-define=MOBILE_WHATSAPP_OTP_ENABLED=true` only for builds that should show the option. The privacy policy must mention WhatsApp/Meta as a processor of the phone number before the option is shown to customers.

## E. Enable in this order
1. Staging with a test number and `WHATSAPP_OTP_PROVIDER=meta`; confirm delivery, Kazakh template, wrong-code/expiry, rate limits, global cap (set it to 3 and watch the 503), deletion with code.
2. Physical-device test: sign in, kill app, session restore, link phone to a Google account, delete.
3. Production flag on for a small allowlist or a single build; monitor Meta spend and 429/503 rates.
4. Review the Kazakhstan prefix list in `backend/app/modules/mobile_phone_auth/kz_phone.py` against the operators' numbering plan.

## Added after the security review (4ca1bdb -> this branch)
| Variable | Default | Notes |
|---|---|---|
| `PRIVACY_CONSENT_ACCEPTED_VERSIONS` | empty | No longer required to start. Empty = onboarding 503 `consent_not_configured`. Set only Legal's exact version; placeholders refuse startup. |
| `WHATSAPP_OTP_REGISTRATION_ENABLED` | false | New phone-only accounts. Keep false in production until the risk is accepted. |
| `WHATSAPP_OTP_PHONE_ONLY_RISK_ACCEPTANCE` | empty | Required in staging/production when registration is true: the id of the owner's written risk acceptance. |
| `WHATSAPP_OTP_DORMANT_DAYS` | 90 | Phone-only accounts idle longer need staff recovery. |
| `WHATSAPP_OTP_VERIFY_LIMIT_PER_IP_10MIN` / `..._PER_USER_10MIN` | 30 / 10 | Verification throttles. |
| `WHATSAPP_OTP_LINK_REQUEST_LIMIT_PER_USER_HOUR` | 5 | Link requests per signed-in user. |
`WHATSAPP_CLOUD_API_VERSION` must look like `v23.0`; `WHATSAPP_CLOUD_PHONE_NUMBER_ID` is the numeric ID from WhatsApp Manager. Run `python -m scripts.check_runtime_config` with the target environment before every restart.
