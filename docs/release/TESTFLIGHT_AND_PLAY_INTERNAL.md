# TestFlight and Google Play Internal Testing

Nothing here is a publication step. Do not upload until the owner approves and the blockers in `RELEASE_BLOCKERS.md` are cleared (or explicitly accepted for internal testing only).

## TestFlight (internal testers first)
1. Apple Developer: App ID `kz.boombala.app` with Push Notifications and Sign in with Apple; APNs auth key uploaded to Firebase.
2. App Store Connect: create the app (bundle id, SKU, primary language Russian, name).
3. Xcode: open `mobile_app/ios/Runner.xcworkspace`, set Team, confirm Signing for Release; set `GOOGLE_IOS_REVERSED_CLIENT_ID` build setting.
4. Increment build number, then archive with the real defines: `flutter build ipa --release $DEFS` (see DEVICE_QA_MATRIX.md).
5. Upload: `xcrun altool`/Transporter, or Xcode Organizer > Distribute > App Store Connect.
6. Resolve the processing email: export compliance (encryption: standard HTTPS only, typically "exempt"), privacy manifest warnings.
7. Internal testing group (up to 100 App Store Connect users): add the QA team, install through TestFlight, run the device matrix.
8. External testing (optional, needs Beta App Review): requires a privacy policy URL, test account credentials, review notes ("payments are intentionally disabled; tickets are sold at the box office").
9. Review notes for later submission: sign-in methods, demo account, explanation of the account deletion path, that no purchases exist.

## Google Play Internal Testing
1. Play Console: create the app (default language Russian, free app), enable Play App Signing.
2. Build the bundle with the upload keystore: `flutter build appbundle --release $DEFS`.
3. Testing > Internal testing > Create release > upload `app-release.aab`, add release notes.
4. Testers: create an email list, add the QA accounts, share the opt-in link.
5. Complete before wider tracks: Data safety form, content rating questionnaire, target audience (adults/parents, not children), ads declaration (none), app access instructions with a demo account, privacy policy URL, account deletion URL and in-app path.
6. Pre-launch report: review crashes and accessibility findings.

## Release hygiene
- Tag the exact commit; build from a clean checkout; keep the defines and keystore out of git.
- One build number per upload; keep a changelog of what each tester build contains.
- Staging builds must never reach a public track.
