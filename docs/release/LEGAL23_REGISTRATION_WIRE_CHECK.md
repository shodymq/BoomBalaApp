# Legal 2.3 registration wire — Flutter vs backend candidate 1f85cb2f (2026-12-16)

Fixes `L23-WIRE-01` (Antigravity review #1). Backend candidate:
`1f85cb2f4dcba87fc1d5165959d364cd962d6e59` (patch `e985888b`, SHA-256
`c7fe97fac5e2fb2c9eff326738a10ab1cd5bb6e4a8e6b1254392a59c4b7e24a3`).

## What Flutter sends now

`POST /api/v1/mobile/auth/phone/password/register`, one request, strict keys:
`phone`, `password`, `consentVersion`, `givenName`, `familyName`, `patronymic`
(text or explicit `null`), `patronymicAbsent`, `adultConfirmed`,
`consentAccepted`, `termsAccepted` (all `true`), `consentLocale` (`ru`|`kk`),
`termsVersion`. No profile write, no `firstName/lastName/middleName`, no flag.
Captured bodies: `legal23_flutter_register_bodies.json` (password redacted).

Other behaviour: age gate (18+) is the first screen of the phone flow; the
patronymic field is required unless "no patronymic in the document" is ticked
(then `patronymic: null`, `patronymicAbsent: true`); `409 consent_outdated`
clears Consent A and Terms, shows a notice and reloads the phone config; adult
onboarding (family module off) sends `{}` and shows no name or second consent.
Versions come from release config: `MOBILE_PRIVACY_CONSENT_VERSION` (=
Consent A `consentVersion`) and `MOBILE_TERMS_VERSION` (now required by the
release script).

## Integration evidence

1. Flutter: `test/features/auth/v2/legal23_registration_wire_test.dart` drives
   the real page -> controller -> HTTP repository (mock transport) and asserts
   the exact bytes of `/register` (RU absent, KK with patronymic, 409 path).
2. Backend: the **verbatim** `adult_consent.py` from the candidate patch
   (`AdultActions`, `validate_adult_actions`) run against those captured bodies
   with a strict `RegistrationRequest` shell (`extra=forbid`, `consentVersion`
   alias) and Jarvis-style document pair (`consentA-2.3` / `terms-2.3`):

   | request | result |
   |---|---|
   | Flutter RU, no patronymic | 201-path accepted |
   | Flutter KK, with patronymic | accepted |
   | Flutter body of the consent_outdated scenario | accepted |
   | stale `termsVersion` / stale `consentVersion` | 409 `consent_outdated` |
   | previous Flutter `0240de94` shape (`firstName/lastName`) | 422 `extra_forbidden` |

Limits (honest): this exercises the candidate's request model and validator,
not its DB, witness or ASGI stack; the base `27e75334` tree is not available
in this workspace, so Jarvis's full TestClient suite was not re-run. PG17/
Redis/HTTPS, signed AAB egress and the approved legal bytes remain pending.
Consent A is linked, not rendered inline: the approved localized text with the
user's name is not available to the client yet and no draft text is hardcoded.
