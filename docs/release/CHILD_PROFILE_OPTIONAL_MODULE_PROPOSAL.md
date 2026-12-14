# Child profiles as an optional module: proposal (nothing is removed)

Date: 2026-12-14. Status: PROPOSAL for Jarvis (backend contract) and the owner/legal
(BB-LEGAL-04). No functionality is deleted. Nothing here activates a new child-data
flow. Legal texts for the child consent (document B) are not part of this change.

## 1. Facts from the code (candidate = release base + #62/#73/#70/#74)

| Question | Answer | Where |
|---|---|---|
| What is stored per child? | `name`, `birth_date`, `gender` (+ owner `user_id`). | `db/models/mobile_child.py` |
| Is gender really mandatory? | **Only in the API schema.** The value set already has `unspecified`; the client form defaults to `unspecified` and does not force a choice. The DB column is NOT NULL with `unspecified` allowed. So making gender optional needs **no migration**: accept a missing value as `unspecified`. | `mobile_children/schemas.py` (`ChildGender`), `onboarding_page.dart` (`_gender = ChildGender.unspecified`) |
| Where do child fields travel? | (1) onboarding payload `children[]`; (2) children CRUD; (3) birthday lead: `childId` -> server-side snapshots `child_name_snapshot`, `child_birth_date_snapshot` visible to authorised staff in the admin; (4) passes link a pass to a child. | `leads/schemas.py`, `leads/service.py`, `passes/service.py` |
| Does child data reach the external CRM/Telegram? | **No.** The outbox payload excludes `childName` / `childBirthDate`; a test asserts it and `_PII_KEYS` scrubs them on erasure. | `leads/outbox.py`, `test_lead_crm_outbox.py:118-119` |
| Ownership (IDOR)? | Enforced by `user_id` in queries; test `test_update_child_not_found_for_another_user` covers update. Delete/read/lead-with-foreign-childId should be covered the same way (verify, see section 5). | `test_mobile_children_endpoints.py:174` |
| Is there a module switch? | **No**, on either side. Only the onboarding Family step is skippable (the list may be empty). | grep: no `children_enabled` flag |
| Deletion | Account deletion erases children rows and scrubs lead snapshots. | `mobile_account_deletion/service.py` |

## 2. Proposal

### 2.1 Make gender optional (small, safe, independent of the legal gate)
- API: `gender` optional on create/update/onboarding; missing means `unspecified`.
  Response unchanged. No migration. Old clients that still send it keep working.
- Client: remove the gender selector from the default flow (keep it as an optional
  field in the child editor, hidden behind "more details", or drop it from the UI;
  product decides). The family scenarios in the app do not use gender
  (confirm with product: pass artwork or copy by gender would be the only use).

### 2.2 Minimise what the family scenarios actually need
Needed for the scenarios that exist today: a label to pick the child in the
birthday request (a name or nickname) and an age or date for the birthday cycle
(reminders, "turns N"). Options for legal to choose, none implemented:
- A. Keep `name` + full `birth_date` (today).
- B. `name` (nickname allowed, no surname) + birth year-month (enough for age and
  reminders; day only needed for the birthday date itself).
- C. `name` (nickname) + birthday day-month + age, no year.
Engineering default if legal has no preference: label is free text "name or
nickname" and the form says no surname is needed (copy by legal).

### 2.3 Module switch on both sides (the real answer to "off while the legal gate is open")
One flag, default OFF in release configuration until a documented GO:
- **Server**: `MOBILE_CHILD_PROFILES_ENABLED` (settings; production boot logs it).
  When off:
  - children router: `404 feature_disabled` for list/create/update/delete;
  - onboarding: `children` must be empty, otherwise `422 child_module_disabled`;
  - leads/birthday request: `childId` rejected with `422 child_module_disabled`;
    request still works with parent contact, date, guests, comment;
  - passes: child-linked passes are not served (parent passes unaffected);
  - **existing rows are not deleted or altered** and remain subject to the normal
    retention/deletion rules; they are just not read or written through the API.
- **Client**: `MOBILE_CHILD_PROFILES_ENABLED` dart-define, default `false`;
  hides the onboarding Family step, the Children entry in Profile and the child
  picker in the birthday form (everything is `SizedBox.shrink`-style, no dead
  buttons). The build script records the value in the evidence file.
- **Both sides must agree**: a client with the flag on against a server with it
  off gets the typed `feature_disabled` and shows the neutral "unavailable" state
  (no retry loop). A client with the flag off never sends `children`/`childId`.
- Negative network test (BB-LEGAL-07): with the flag off, a captured session
  from install through onboarding, profile, birthday lead and deletion contains
  **no request with child fields** and no `/children` calls.

### 2.4 When legal opens the gate (separate GO, not this change)
Document B (child data) accepted separately, by a parent/representative, per
purpose, **before** the first child field is transmitted; event recorded in the
consent-event table from `LEGAL_FLOW_AUDIT_2026-12-14.md` section 3; withdrawal
removes the child record or disables the module for that user; cross-account IDOR
tests run for every endpoint (section 5).

## 3. What I propose to implement, and in what order
1. Gender optional (server schema + client default) with tests. Small. Needs Jarvis' OK
   on the contract, no legal dependency.
2. Module flag on both sides, default OFF in `build_android_release.sh`
   (`MOBILE_CHILD_PROFILES_ENABLED=false` hard-checked like the payment/OTP flags)
   with tests for every OFF path above.
3. Minimisation option chosen by legal (2.2).

I have **not** started 1-3 in code: the contract change touches backend modules owned
by Jarvis and the choice in 2.2 is legal's. Say go and which of them, and I will
open a stacked draft PR for review by Antigravity.

## 4. Risks if the module stays as is
- Child name and date of birth are collected today under one combined adult
  checkbox. That does not match the separate-consent requirement of the package
  (document B, parent/representative statement). Under the package this is a
  BLOCKER for public release unless the module is OFF.
- Data Safety must declare the child fields as collected (name, DOB, gender) while
  the module is reachable, even if hidden in the UI; hiding in the UI is not evidence.

## 5. Tests to add or verify before any GO
- Cross-account: read/update/delete child, create lead with another user's
  `childId`, pass link to another user's child: all `404`, identical error shape.
- Flag OFF on server: every route above returns the typed disabled error; nothing is
  written.
- Flag OFF on client: no widget or request mentions a child; golden/widget test at
  320dp / 1.5x text RU/KK.
- Erasure: children rows, lead snapshots and pass links are removed or scrubbed.
