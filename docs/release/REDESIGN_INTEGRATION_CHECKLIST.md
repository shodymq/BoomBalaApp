# Redesign integration checklist (minimal)

Base for the merge: `claude/unified-auth-account-linking` at `e38cb92` (Integration GO), plus `claude/mobile-release-engineering` (scripts and docs only, no `lib/` changes).
The redesign changes the presentation layer. This list is what must survive it. Anything not listed here is the redesigner's call.

## 1. Before merging
- [ ] Rebase or merge the redesign onto `e38cb92` (not onto `main`: `main` lacks unified auth, OTP, deletion and the push split).
- [ ] Expect conflicts in these presentation files, which `e38cb92` also changed since `main`:
  `features/profile/presentation/pages/profile_page.dart`, `features/auth/presentation/pages/social_auth_gate_page.dart`,
  `features/auth/presentation/widgets/phone_otp_panel.dart`, `features/account_deletion/presentation/account_deletion_page.dart`,
  `features/onboarding/presentation/pages/onboarding_page.dart`, `features/birthdays/presentation/pages/birthdays_page.dart`,
  `features/contacts/presentation/pages/contacts_map_page.dart`, `features/requests/presentation/pages/request_page.dart`,
  `features/promotions/presentation/pages/promotion_detail_page.dart`, `app/widgets/star_kids_quick_actions_sheet.dart`,
  `core/design_system/` (`bb_motion.dart`, `sk_splash_view.dart`, `sk_stepper.dart`, `star_kids_birthday_package_card.dart`).
  Rule for each conflict: take the redesign's layout, keep `e38cb92`'s calls, guards and copy keys.
- [ ] Do not edit `data/`, `domain/`, `controllers/`, `app/config/`, `app/di/`, `main.dart` in the redesign branch. If the new UI needs something there, it is a separate small commit that a reviewer looks at.

## 2. Behaviour the new screens must keep
| Area | Must keep | Where it lives |
|---|---|---|
| Sign-in | Google and Apple via Clerk; Apple button only if `AppEnvironment.appleSignInEnabled`; no phone-only registration | `mobile_auth_controller.dart`, `social_auth_gate_page.dart` |
| WhatsApp OTP | Panel shown only if `AppEnvironment.whatsappOtpEnabled` (off in release builds) | `phone_otp_panel.dart` |
| Staging login | `StageDeviceLoginPanel` and dev login render only when `isStageDeviceLoginAvailable` / `isDevLoginAvailable`; never move these checks into widgets that ignore them | `social_auth_gate_page.dart` |
| Payments off | Every "buy" entry goes through `TicketSales` (off = prices sheet); no new purchase button that bypasses it; no "после оплаты" copy | `features/tickets/presentation/ticket_sales.dart` |
| Request forms | Hidden when `AppEnvironment.requestFormsEnabled` is false | birthdays, request pages |
| Account deletion | Re-auth step, Apple re-consent step, the "pending" and "Apple not confirmed" states and their texts | `account_deletion_page.dart` |
| Sign-in methods | The future «Способы входа» screen uses `SignInMethodsController` only; errors `identity_belongs_to_other_account`, `last_sign_in_method`, `sign_in_method_removal_pending`, `reauthentication_failed` each need a visible message | `sign_in_methods_controller.dart` |
| Push | System notifications and marketing are separate toggles; marketing default off; registration passes `marketingEnabled` | `push_token_repository.dart` |
| Customer QR | Text "not a ticket, not proof of entry" stays | customer QR page |
| Avatar | Photo picker flow (`avatar_pick_flow.dart`), no camera or full-library permission | profile |

## 3. Copy and assets
- [ ] Every new or changed string exists in Russian and Kazakh; Kazakh goes to native review (no machine translation).
- [ ] Image assets added by the redesign: no people's photos without consent, no stock with unknown licence; remove unused large files from `assets/images/`.
- [ ] App icon changes: regenerate both `ios/Runner/Assets.xcassets/AppIcon.appiconset` and Android `mipmap-*`; the 1024 px iOS icon has no alpha channel.
- [ ] Do not add `NS*UsageDescription` or Android permissions for decorative features.

## 4. Gate before calling the integration done
1. `flutter analyze` clean, `flutter test` green (the payments-off, flag and deletion tests must not be deleted or skipped to make the merge pass).
2. Widget tests that the redesign breaks are updated to the new UI, not deleted or skipped.
3. One iOS and one Android store-shaped build through `scripts/release/build_ios_appstore.sh` and `scripts/release/build_android_release.sh production`; both end with `RESULT: PASS` from `verify_release_binary.sh`.
4. A short manual pass on one device: sign-in (Google, Apple), profile, children, tickets list and QR, prices sheet instead of purchase, account deletion up to the confirmation step (do not confirm on a real account), push toggles.
5. Reviewer sees a diff where `lib/**/data`, `lib/**/domain`, `lib/app/config` are unchanged, or each change is explained.
