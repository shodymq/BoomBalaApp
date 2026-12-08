# Privacy policy and account deletion: what must exist before Play submission

Owner/Legal provide the text and hosting; engineering has built the technical side.

## 1. Hosted privacy policy (HTTPS, public, no login)
Must state: operator identity and contact; data collected (name, email, phone, Google/Clerk identifiers, children's names, dates of birth and gender, optional avatar, birthday request details, ticket and visit history, loyalty balance, push token only if enabled); purposes; that data is copied to the center's CRM so a manager can respond to requests (name/phone/date/guests/comment, not children's names or birth dates); processors (Clerk, Google sign-in, hosting, Firebase only if enabled); retention periods; user rights and how to exercise them; children's data handled as parent-provided; no payment data (online payments disabled); contact for deletion. The URL goes into `MOBILE_PRIVACY_POLICY_URL`; the approved version string into `MOBILE_PRIVACY_CONSENT_VERSION`.
Kazakh and Russian versions should both exist for Kazakhstan users; Kazakh needs native review.

## 2. Account deletion (Google Play requirement)
- In app: Profile -> Delete account (in #56). Backend erases personal data, scrubs unsent CRM copies and sends a `redacted` event to the CRM receiver (tombstone).
- Web: `docs/account-deletion/web/index.html` is a request form. Fill its placeholders, host it at a stable HTTPS URL, and enter that URL in Play Console -> App content -> Data safety -> account deletion. Confirm who processes web requests and within what time (the backend maintenance timer processes queued requests; verify it is enabled on the server).
- Legacy accounts created without a Clerk identity cannot self-delete in the app; the web form covers them.
- Legal to decide: which records must be retained (tickets, visit and loyalty ledger, legal records) and for how long; see `docs/account-deletion/DATA_INVENTORY_AND_RETENTION.md`.

## 3. Verified vs not
Verified by automated tests: erasure of local data, CRM redaction ordering, tombstone behaviour. Not verified: deletion on a physical device with a real Google account, the hosted web page, receiver-side durable tombstone in production (Jarvis/Antigravity acceptance pending).
