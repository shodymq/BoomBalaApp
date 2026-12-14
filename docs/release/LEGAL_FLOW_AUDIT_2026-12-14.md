# Onboarding and legal flow: technical audit against legal package 2.0-draft.1

Date: 2026-12-14. Scope: what the Flutter app and the backend actually do today,
compared with the technical requirements in the legal package (`01-audit`,
`03-release-gates` BB-LEGAL-02/03/04/07, `04-consents` A-F).

**Status of the legal texts: DRAFT.** This document contains no legal wording,
approves no text, and does not choose a consent version. Wording, hosting and
the effective date are the owner's and the lawyer's. Everything below is about
mechanics: where a text would be shown, what gets stored, what is blocked.

Code state audited: `claude/mobile-public-release` (62ea599) merged with PRs
#62, #73, #70, #74 (conflict-free trial merge, reported on Issue #11). Backend for Auth V2: e58838dc.

## 1. What exists today

| Required mechanic | Today | Evidence |
|---|---|---|
| Terms shown and accepted separately | **Not implemented.** The Terms link is a plain link on the sign-in screen, only when `MOBILE_TERMS_URL` is set. No acceptance control, nothing stored. | `social_auth_gate_page.dart` `_legalLinks`; no terms field in `MobileUser` |
| Account-data consent (A) | **One combined checkbox** "I agree to the processing of personal data" at the last onboarding step (and a checkbox on the phone-register page). Not separate per purpose; the checkbox label and the (non-)link text are hard-coded Russian/Kazakh strings. | `onboarding_page.dart` `_consent`; `phone_password_flow_page.dart` |
| Separate child-data consent (B) | **Not implemented.** Children are collected in the onboarding step before the single consent, and the same checkbox covers them. No parent/representative statement, no per-child record. | `onboarding_page.dart` Welcome -> Profile -> Family -> Consent |
| Disclosure before external auth (Google/Clerk) | **Not implemented.** The Google/Apple buttons start the provider flow immediately. Legal links are shown only if URLs are configured, and are not an affirmative notice. Consent is recorded only after sign-in, at the end of onboarding. | `social_auth_gate_page.dart` |
| Consent version change handling | **Partial.** Server checks the version against an allow-list when onboarding completes (422 `consent_version_not_accepted`) and for Auth V2 register. A user who already consented to an older version is **never re-asked**: the client does not compare `profile.privacyConsentVersion` with the build's version, and the server has no "re-consent required" signal (the package asks for 409 on version change). | `MobileOnboardingService._ensure_consent_version_accepted`; no client comparison |
| Optional purposes can be refused | **Not applicable yet.** There are no optional purposes in the app (no marketing, WhatsApp, media consents; push is off). When they appear they need their own unchecked toggles. | no such code |
| Evidence record | **Minimal.** One timestamp and one version string on the user row. No document hash, language, method, grant/revoke history, subject/representative. | `mobile_user.privacy_consent_at/_version` |
| Privacy / Terms / delete-account links | Privacy: link in onboarding (only if URL configured) and sign-in. Terms: sign-in only. **Delete-account web URL is not linked anywhere in the app** (in-app deletion exists under Profile). | `app_environment.dart`; grep for a delete-account URL: none |
| Placeholder protection | **Good.** A build with a version containing `pending/placeholder/todo/draft/example/tbd` is refused at start in production, and the server rejects the same markers. A "2.0-draft.1" version string cannot ship. Release script also refuses an `http`/placeholder privacy URL. | `validatePrivacyConfiguration`; `is_placeholder_consent_version` |
| In-app text when the policy URL is empty | The onboarding shows the sentence "the privacy policy will be connected before the production release". In a release build the empty URL is refused at start, so users never see it; in dev it is visible. | `_privacyPolicySubtitle` |

## 2. Gaps by release gate

- **BB-LEGAL-02** (public pages): the app only needs three build-time URLs
  (privacy, terms, delete-account). Privacy and Terms exist as config; the
  delete-account URL does not. Hosting and approval are not engineering's.
- **BB-LEGAL-03** (A/B/C consents, gate before transmission, 409 on version change):
  gaps = no Terms acceptance, no separate A/B, no pre-auth notice, no re-consent
  on version change, no immutable document snapshot/hash, no event history.
- **BB-LEGAL-04** (child data): see `CHILD_PROFILE_OPTIONAL_MODULE_PROPOSAL.md`.
- **BB-LEGAL-07** (SDK and data-flow evidence): see `DATA_SAFETY_EVIDENCE_2026-12-14.md`.

## 3. Minimal technical solution (mechanics only, no wording)

Everything below is driven by a **consent manifest** that legal supplies and the
owner approves; engineering ships only the machinery and an empty/disabled state.

1. **Manifest** (server-owned, served to the app): list of documents
   `{id, kind: terms|privacy|account|child|cross_border|..., version, sha256,
   locale, url, required, effectiveFrom}`. The app renders the screen from the
   manifest; if the manifest is missing, draft, or has a placeholder marker, the
   app fails closed (sign-in blocked, honest "service temporarily unavailable"
   state), exactly as `validatePrivacyConfiguration` does for the version today.
2. **Order of screens** (each step shows the *full text or a link plus
   "read" state* before its control is enabled; texts are legal's):
   notice before external auth -> sign-in -> Terms acceptance (separate) ->
   account consent (separate) -> child consent only when the user adds a child
   (the child module, if enabled) -> optional purposes unchecked.
3. **Server event model**: append-only `consent_events(user_id, document_id,
   version, sha256, locale, method, granted, representative_of_child_id?,
   created_at, idempotency_key)`. `mobile_users.privacy_consent_*` stays as a
   denormalised "latest" for compatibility. No UPDATE of history.
4. **Version change**: `/me` (or the session response) carries
   `consentRequired: [documentIds]`; the client shows the re-consent screen
   before Home. Mutating endpoints that need a consent answer 409
   `consent_outdated` with the document ids (the package's 409).
5. **Withdrawal**: a settings row per optional purpose and a "withdraw" action
   writing a `granted=false` event; account-level withdrawal = existing deletion.
6. **Links**: Settings/Profile and the sign-in screen show privacy, terms and
   delete-account from the manifest; the delete-account URL is also what goes
   into Play Console (the same page, one source of truth).

**What can be built without legal text** (none of it is implemented in this PR; each
needs a go and, for the server parts, Jarvis): (a) fail-closed gate when the
manifest/version is draft (already true for the version string today); (b) a
`MOBILE_DELETE_ACCOUNT_URL` build setting (https, hidden when empty, required in
production) with links from Profile and the sign-in screen; (c) the consent-event
table, the 409 `consent_outdated` contract and the re-consent screen behind a flag
that is OFF, tested with neutral fixtures ("Document A, version X") that are never
shipped. (c) needs the final document list from legal and Jarvis' backend contract.

## 4. Not changed / not decided here

- No privacy, terms or consent wording was written or edited.
- The `2.0-draft.1` documents were not hosted, linked or compiled in.
- The consent version used for any real build must be supplied by the owner after
  legal approval; the build refuses draft values.
- Whether Terms acceptance is a hard gate for browsing the public catalogue is a
  product/legal decision (package BB-LEGAL-13 prefers a public catalogue without
  mandatory login where possible).
