# Mobile localization plan (RU / KK)

Status: plan only. No mass rewrite until the designer's redesign branch lands,
because almost every affected file is also touched by the redesign.

## Current state (measured 2026-12-09 on `claude/mobile-public-release`)

- Mechanism: `AppL10n.of(context).t(ru, kk)` plus named getters in
  `lib/core/l10n/app_l10n.dart`. No ARB / `intl` code generation.
- Already bilingual: ~375 string literals.
- Russian-only literals in `lib/` (excluding seed / curated content): **~809**.

| Area | RU-only literals | Visible in Android V1 (payments off)? |
| --- | --- | --- |
| tickets | 153 | partly: list and detail yes; purchase / payment sheets are hidden in V1 |
| requests | 126 | no while `MOBILE_REQUEST_FORMS_ENABLED=false` (fallback text only) |
| auth | 94 | yes: sign-in, errors |
| passes | 65 | list yes; purchase is hidden in V1 |
| profile | 37 | yes |
| onboarding | 36 | yes, first-run |
| home | 35 | yes |
| menu | 34 | yes |
| branches | 31 | yes |
| contacts | 29 | yes |
| loyalty | 26 | yes |
| request_history | 24 | yes |
| other | ~120 | mixed |

Counting rule: single-quoted Dart literals that contain Cyrillic, outside
`.t(...)` arguments and `_kk ?` getters, comments excluded. Seed and curated
data files are content, not UI copy, and are listed separately below.

## Order of work

1. **V1 blockers, before the public release (small, low-conflict):**
   the screens a Kazakh-language user sees in the V1 flow: auth errors,
   onboarding, the ticket list and detail, the bonuses screen, account deletion,
   and the error / empty / retry states. Estimate: ~250 literals. Use the
   existing `t(ru, kk)` pattern; add no new mechanism.
2. **After the redesign merges:** the rest of profile, menu, home, branches,
   contacts and request history, done on top of the redesigned widgets so the
   work is not repeated.
3. **V1.1, together with payments:** the ticket / pass purchase and payment
   flows (PAY-01..03 scope) and request forms (when the CRM receiver is
   accepted).
4. **Content:** branch, promotion and price seed / curated data must come from
   the backend in both languages. A backend task, not client copy.

## Rules

- The Kazakh text comes from a native-speaker reviewer; do not machine-translate
  and ship. Keep a list of strings awaiting review.
- Do not interpolate raw backend codes into UI copy. Map them to labels with
  a neutral fallback (see `IssuedTicket.statusLabels`).
- Add a CI guard after step 2: a test that fails on new Russian-only literals in
  `lib/` outside an allowlist, so the count only goes down.
- The Kazakh translations need human sign-off; that is an external dependency.
