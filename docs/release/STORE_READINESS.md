# App Store and Google Play readiness (V1)

Facts below were read from the repository at `main` `a444e32`. Store policy statements reflect my knowledge of the requirements; **re-check the current App Store Review Guidelines and Google Play policies before submission** (they change).

## Identifiers, signing, entitlements
| Item | Finding | Status |
|---|---|---|
| iOS bundle id | `kz.boombala.app`; Release/Profile builds fail unless it is exactly that (Xcode build phase) | OK in repo |
| Android applicationId | `kz.boombala.app`; Gradle refuses anything else | OK in repo |
| Android signing | Release requires `RELEASE_*` or `ANDROID_KEYSTORE_*` env; no debug signing fallback | Owner must provide upload keystore |
| iOS signing | `CODE_SIGN_STYLE = Automatic`, **no `DEVELOPMENT_TEAM` set** | Owner must provide Apple team and provisioning |
| iOS entitlements | `aps-environment` (production for Release), Sign in with Apple | Enable both capabilities on the App ID |
| Version | `pubspec.yaml` `0.1.0+1` | Set marketing version and build number per upload |
| iOS min | 13.0 | confirm against Flutter 3.44 requirement at archive |
| Android permissions | `INTERNET`, `POST_NOTIFICATIONS` only (debug/profile add INTERNET) | minimal, OK |
| iOS usage strings | none; photo selection uses `ImageSource.gallery` (system picker), camera is not used | verify avatar upload on device; add `NSPhotoLibraryUsageDescription` only if the OS demands it |
| ATS | `NSAllowsLocalNetworking=true` in release Info.plist | remove for production if not needed (follow-up F7) |
| Privacy manifest | no app-level `PrivacyInfo.xcprivacy` in `ios/Runner` (only pods carry one) | check the App Store Connect upload warnings; add one if required-reason APIs are flagged |
| Google iOS URL scheme | `GOOGLE_IOS_REVERSED_CLIENT_ID = ""` in all configurations | **Blocker for iOS Google sign-in**: owner must supply the reversed client id |

## Sign-in configuration (all UNVERIFIED without owner assets)
- Clerk production instance publishable key (`MOBILE_CLERK_PUBLISHABLE_KEY`); the dev `pk_test_...` key must not ship.
- Google: `MOBILE_GOOGLE_SERVER_CLIENT_ID`, `MOBILE_GOOGLE_IOS_CLIENT_ID`, `MOBILE_GOOGLE_IOS_REVERSED_CLIENT_ID`, Android OAuth client with the release SHA-1/SHA-256.
- Apple: Sign in with Apple capability and Clerk/Apple service configuration for `kz.boombala.app`. Guideline 4.8 is satisfied only if Apple sign-in is offered next to Google, which it is.
- Firebase/APNs: production Firebase files are committed (client config); APNs auth key must be uploaded to Firebase by the owner.

## Account deletion: BLOCKER (implemented in PR #53, not merged)
Status: PR #53 (`claude/account-deletion`) implements in-app deletion, a backend endpoint, a deletion journal and a scheduled job. It is not merged and needs the owner's explicit permission plus the Legal and DevOps gates listed in `OWNER_ACTIONS.md`. The text below is the original finding.

The app lets people create an account (social sign-in) and store personal data including children's names and birthdays, but **there is no in-app account deletion and no backend delete endpoint** (the backend route table has `DELETE` only for avatar, a child and the notification device). Apple (5.1.1(v)) and Google Play require in-app account deletion for apps that create accounts, and Google also requires a web link. Needs a product decision and a separate PR: request deletion flow (immediate or via a staff-processed request), backend support, retention rules for tickets and legal records. I did not build it (feature freeze).

## Privacy disclosures (draft inputs for the owner and Legal)
Collected: name, phone, email, social-sign-in identifiers, children's names, dates of birth and gender, optional avatar photo, request details (birthday date, guests, comment), ticket and visit history, loyalty balance, push token and device info, app-open attribution for campaigns. Not collected: precise location, contacts, payment data (payments off). Children's data makes this a parent-directed app handling minors' information: do not select a Kids category; check Apple's guidance and Google's Families policy applicability and state the parent as the data subject. A hosted privacy policy URL and an approved consent version are required (see CONTRACT_AUDIT C2).

## Fixtures, mocks and placeholders
- Release binaries contain no dev-login, QA fixtures, purchase UI or payment endpoint strings (UTF-8 and UTF-16 scan, PR #49).
- Dev fixtures are gated by `allowsDevelopmentFixtures` (development/test only).
- `assets/images/` bundles a file named like an Instagram download (`645959303_..._n.jpg`) : confirm image rights. The prompt doc was moved out of the bundle to `docs/redesign/IMAGE_PROMPTS.md`.
- Branch data comes from the API; the unresolved placeholder carries no address, hours or phone.

## What the owner must provide
1. Apple Developer team, App ID with Push and Sign in with Apple, APNs key, provisioning and distribution certificate; App Store Connect app record.
2. Google Play developer account, app record, upload keystore, Play App Signing enrolment.
3. Clerk production key; Google OAuth client IDs (server, iOS, reversed, Android SHA fingerprints); Apple service configuration.
4. Hosted privacy policy URL and approved consent version; terms of use if desired; support URL and email.
5. Decision and legal text for account deletion and data retention.
6. Final app name, subtitle, description, keywords, categories, age rating answers, review contact and demo accounts with sample data.
7. Screenshots, icon and feature graphic approval; confirmation of rights to bundled photos.
8. StarKids branch data and brand decision (see V1 doc), production branch/price/rules/package data.
9. Staging backend URL, test Google and Apple accounts, staging seed approval.
