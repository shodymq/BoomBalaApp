# Google Play Console: owner action list, derived from the candidate artifact

Date: 2026-12-14. Written from what the candidate AAB actually contains, not from
assumptions. **Nothing is to be uploaded, rolled out or published from this list
until the owner says GO.** Engineering never holds the keystore password and never
uploads to Play.

Artifact facts (candidate, verification build; the owner's build will have a different
SHA-256, API host, Clerk key and signature, and must be re-checked the same way):

| Fact | Value | Check |
|---|---|---|
| Package (`applicationId`) | `kz.boombala.app` | `verify_release_binary.sh` ok |
| `versionName` / `versionCode` | `0.1.0` / `1` (from `pubspec.yaml` `0.1.0+1`) | `check_android_platform.py` ok; first upload may use 1; every later upload must be higher |
| `targetSdk` / `minSdk` | 36 / 24 | ok (Play requires a current target; 36 satisfies it) |
| 16 KB page size | arm64-v8a and x86_64: 4 native libraries each, all PT_LOAD segments 16 KB aligned | ok |
| Debuggable | no | ok |
| Debug bypass | no `dev-login`, `auth/dev`, `kaspi`, `freedompay` strings in `libapp.so` | ok |
| Permissions (merged) | `INTERNET`, `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS`, `USE_BIOMETRIC`, `USE_FINGERPRINT`, `USE_CREDENTIALS`, `CREDENTIAL_MANAGER_SET_ORIGIN`, `WAKE_LOCK`, `c2dm.RECEIVE`, own `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | no camera, media, location, contacts, ad-id |
| Signature | the owner's upload key only. The build script refuses to finish unless the bundle's certificate equals the keystore alias and `ANDROID_UPLOAD_CERT_SHA256` | script |
| Google Play app-signing SHA-256 (given by the owner) | `38:01:FC:EF:7E:DD:2A:59:41:F6:03:23:62:C9:D7:60:B9:27:87:43:3A:8A:E7:8D:68:F8:4B:53:B0:A4:EF:C3` | informational: **this is Google's key, not the one in the AAB**; the AAB must be signed by the upload key |

## A. Before building (owner, on the owner's Mac)

1. Run the signing flow from `docs/release/ANDROID_UPLOAD_KEY.md` section 5 or, simpler,
   `scripts/release/owner_build_android.sh production`. The password is typed hidden
   in the owner's own terminal. It is not an argument, not written to disk, and not sent to
   GitHub, chat or an agent. The script prints the certificate SHA-256 from the keystore and asks
   the owner to confirm it matches the value recorded when the key was created.
2. Provide only non-secret values to the script: production API URL, hosted privacy URL,
   **approved** consent version (the build refuses `draft`, `pending`, `placeholder`, `todo`,
   `example`, `tbd`), `pk_live_` Clerk key, Google Web client ID, last uploaded versionCode.
3. Keep these OFF for this candidate (the script enforces it): payments, WhatsApp OTP,
   request forms (unless the CRM receiver is accepted), Firebase/push.

## B. After the build, check the evidence (no upload yet)

- `mobile_app/build/release-verify-android-production.txt` must end `RESULT: PASS`.
- `mobile_app/build/release-evidence-android-production.txt` must say
  `signing_certificate_check: MATCH`. Send the evidence file (no secrets) to engineering.
- Compare the evidence AAB SHA-256 with the file that will be uploaded.

## C. Play Console tasks that depend on this artifact

Order matters; each item states what the artifact implies.

1. **App content -> Privacy policy**: HTTPS, public, no login. Must be the approved page
   (legal package says `/privacy`), not a draft. Current legal package is `2.0-draft.1`:
   **do not enter a URL until the page is approved and live.**
2. **App content -> Data safety**: do not submit from the draft table. Use
   `DATA_SAFETY_EVIDENCE_2026-12-14.md` and the open items: Clerk contacts its server at
   app start (observed); Firebase is in the binary (off by flag) and its initialiser runs at
   process start; the child module collects name, date of birth, gender while ON. Decide
   the Lazy-Clerk and child-module questions first; they change the answers.
3. **App content -> Account deletion**: in-app path exists (Profile, delete account). A web
   URL is also required and must be a live, approved page; the app does not link to it yet.
4. **App content -> Target audience and content**: decide with legal. The package says
   declare 18+ only after the real onboarding is reviewed; the app has a mascot and a
   family theme and collects children's data, which can make the reviewer treat it as
   child-directed. Do not choose 18+ merely to avoid Families requirements.
5. **App content -> App access**: provide a working reviewer account with synthetic data
   and instructions (Google sign-in and local login), no staff phone number, no dev bypass
   (none exists in the binary). Needs a reviewer account on the production backend: owner
   gate, not created by engineering.
6. **App content -> Ads**: "No ads" is consistent with the binary (no ad SDK, no AD_ID).
7. **Permissions declarations**: none of the restricted permissions are used. The
   notification permission is declared by the Firebase dependency; push is off, so the
   app must not ask for it at runtime in this release (confirm on the physical phone).
8. **Store listing**: remove an address that does not match the operator's real
   location (legal package: Shymkent vs Almaty), confirm all branches. Screenshots from
   the real app with synthetic data.
9. **App signing**: Play App Signing is already set up (the SHA-256 above). Copy the
   **SHA-1** of the app-signing certificate from Play Console -> App integrity and add it to
   the Google Cloud Android OAuth client (builds installed from Play are signed by Google's key).
   Also keep the upload-key SHA-1 for sideloaded and internal builds. Clerk: if its
   dashboard asks for Android certificate fingerprints, enter both SHA-256 values (upload and
   app-signing). The Clerk side was configured by the owner and is not verified end to end.
10. **Release track**: Internal testing first (Data safety form is not required for an
    internal-only track, but is required before any closed/open/production track).
    Upload only after GO from the owner. Production rollout is a separate decision.

## D. Hard stops (do not proceed until each is closed)

- Legal documents approved, hosted, RU/KK, no placeholders; consent version approved.
- Clerk production and Google OAuth verified with one real end-to-end login on a
  dedicated device (not yet done).
- FL-P1-03 physical-phone acceptance sheet returned.
- Decision on Lazy-Clerk and the child module (see the proposals).
- Owner approval to upload. Nothing in this repository uploads.
