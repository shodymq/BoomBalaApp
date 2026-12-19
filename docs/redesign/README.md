# Boom Bala mobile redesign: one brand, two interfaces

The app follows the visual language of https://boombala.kz (source: `shodymq/boombala`
PR #68 head `5d85e36`, read only). Visual language only: no prices, package names or copy were
imported from the site. Data still comes from the existing app APIs.

![before / app / site](screens/compare_before_app_site.png)

Left: app before (coral on cream). Middle: app now (iPhone 17 Pro Max simulator). Right: boombala.kz at phone width.

Galleries (`screens/`): `gallery_01_brand_match.png`, `gallery_02_screens_ru.png`,
`gallery_03_secondary_states.png`, `gallery_04_kazakh.png`. Device captures: `sim_after_auth.png`,
`sim_auth_text_xl.png` (accessibility-extra-large text), `sim_before_auth.png`.

## Design tokens (Flutter)

| Area | Where | Value |
|---|---|---|
| Palette | `lib/core/design_system/sk_color_scheme.dart` (`SKColors`) | paper `#FBF9FF`, ink `#1D1236`, muted `#5C5075`, line `#E7DFF7`, grape 50..900 (brand `#4D1BA3`), sun `#FFC60A` (+ edge `#B98600`), lava `#FF7A1A` |
| Semantic scheme | `SKColorScheme.light()/dark()` | `cta`, `accent`, `sun`, `slab`, `onSlab`, `hairline`... Dark is derived from grape-900 (the site is light only) |
| Type | `sk_design_tokens.dart` (`SKTextStyles`) | Nunito 900/800 for display, buttons, nav, prices; Onest for body. Body falls back to Nunito Regular (Onest lacks Kazakh letters) |
| Fonts | `google_fonts/` (bundled, OFL) | Nunito Regular/ExtraBold/Black, Onest Regular/SemiBold; no runtime download |
| Radius | `SKRadius` | md 16, lg 24 (cards), xl 32 (hero, sheets), pill |
| Shadows | `SKShadows` | `soft` (site `--shadow-soft`), hard bottom edges for buttons |

## Components

- `PrimaryButton` / `SecondaryButton` / `BBPillButton`: 56 px pills, hard bottom edge collapsing on press. Label scale capped at 1.3.
- `GlassBottomNav`: solid paper bar, violet active pill + yellow underline, yellow centre QR button. Text scale capped at 1.15.
- `GlassAppBar` / `GlassIconButton`, `SolidCard`: paper bar, ringed round buttons, flat cards with `soft` shadow.
- `bb_brand.dart`: `BBLogo`, `BBMascot` (11 poses), `BBWave`, `BBBurst`, `BBUnderline`, `BBHeroSlab`,
  `BBSectionHeading`, `BBStatusPill`, `BBStatePanel` (mascot empty/error panel used by secondary screens).
- Brand assets in `assets/brand/` (logo + mascot) copied from the site repo.

## Screens

| Screen | State |
|---|---|
| Splash, Auth gate | Redesigned. Verified on the simulator, including accessibility-extra-large text |
| Onboarding | Redesigned (mascot welcome, branded steps, segmented progress) |
| Home (new family, returning, checked in, active ticket, children, birthday, quick actions) | Redesigned |
| Tickets (stub cards, passes, empty, error) | Redesigned (list); detail screens inherit tokens |
| Birthdays | Redesigned; stale static copy removed (see below) |
| Profile / Family | Redesigned: violet header, stats, cards, child avatars. Invented name, e-mail and counts removed |
| Promotions, promotion detail, content blocks | Redesigned; developer-style placeholder copy removed |
| Branches, Notifications, Menu, Contacts, Request history, Request form, Loyalty | Token and component pass plus `BBStatePanel` states. No bespoke data layouts |

## Boom mascot poses (P0 batch)

Six new poses from `BOOM_ASSET_BRIEF.md` are integrated through the existing `BBMascotPose` enum
(`bb_brand.dart`: asset, aspect, hero placement, text-column fraction). No second image system.

![six poses in real screens](screens/gallery_06_boom_poses.png)

| Pose | Screen / state | Notes |
|---|---|---|
| `ticket_offer` | Home, new family hero | returning family keeps `jump`, checked-in keeps `thumbs` |
| `empty_hands` | Tickets, empty state | 190 px, inside the state card |
| `gift_balloons` | Birthdays main hero | text column 60 % |
| `celebrate` | Birthday-request success (`Заявка принята`) | new violet header replaces the plain status banner |
| `megaphone` | Promotions hero | text column 62 %, title scale capped at 1.1 so words never break |
| `beckon_walk` | Onboarding welcome | mirrored in the slab so he walks toward the CTA |

Asset quality: the delivered PNG/WebP files were RGB on a black background (no alpha). They were keyed to real alpha
(flood-fill matte, pocket removal, edge decontamination) and re-encoded as WebP, 100-152 KB each, checked on violet and light
backgrounds. None was rejected; identity drift is minor. For the next batch: deliver real alpha or pure `#000` background, no baked
floor shadow or glow, keep the fleece smooth and the crown consistent.

Final visual QA: `celebrate` was cropped at the card's right corner on the device after the first placement; moved/reduced (170 px, inset 14/12) and re-checked on the device at normal and large text, no crop or overlap. Identity sheet `screens/boom_identity_sheet.png`: face, flame crown, chest emblem, glowing seams, orange-soled boots and render style are consistent across all poses; minor variation only (crown flames slightly darker on `empty_hands`, `gift_balloons` smirk). Known, not touched: the existing confetti overlays the success text for about 2 s.

Verification: device captures (iPhone 17 Pro Max, `sim_pose_*.png`, text at accessibility-large `sim_pose_promotions_text130.png`) for
Birthdays, Promotions and the success header; widget renders for Home, empty Tickets and Onboarding (RU and KK, 100 % and 130 % text,
`gallery_07_boom_poses_kk_text130.png`), failing on any overflow. Not captured on the device: Home new-family, empty Tickets and
Onboarding (the synthetic user already has tickets and finished onboarding), and KK on the device. Decode size is bounded by `cacheHeight`.

## UX and motion

See `UX_19_PRINCIPLES.md` (19 principles, applied and rejected, with evidence) and `MOTION_SYSTEM.md` (tokens, components, rules). Device evidence: `video/success_after.mp4`, `video/tabs_after.mp4`, `screens/motion_*`.

## Kazakh (KK)

- Only Profile used localisation before. `AppL10n.t(ru, kk)` now covers chrome of: navigation, auth,
  onboarding, Home, Tickets, Birthdays, Promotions. The KK wording needs a native-speaker review.
- Still Russian in KK: dynamic status strings, bonuses/loyalty, menu, contacts, notifications, branches,
  request form and history, API-provided content.
- Glyphs: Onest lacks Ә Ғ Қ Ң Ө Ұ Ү Һ І; fixed with the Nunito fallback (`gallery_04_kazakh.png`).

## Data honesty changes

- Profile no longer shows a fake name (`Айгерим А.`), a fake e-mail or fake counts (`3 праздника`, `2 детей`); child avatars use an initial instead of gender emoji.
- Birthdays: the static WOW/STAR/MAGIC comparison and the "3000 м²", "безлимит" claims were removed. The
  screen now explains the request flow and states that a request is not a booking. Package cards still come from the API.
- Pricing V4.2 (PR #68) names the packages HAPPY / STAR / BOOM BALA PARTY with backend-owned prices. The app does not
  hard-code them; it will show them when the backend serves the new catalog.

## Signed-in QA on the iPhone simulator

Debug build against an isolated local backend (own Postgres cluster on port 54390, synthetic parent, two children, two
tickets, published promotions, one package). Nothing production, no real data, no payments. Gallery:
`screens/gallery_05_device_signed_in.png`.

Flows exercised on the device: dev-login sign-in, Home, Tickets list, ticket detail with a real signed QR, Birthdays,
Promotions, Profile, language switch RU to KK and back to a live KK UI, drawer, onboarding (3 steps, real submit),
logout, session restore after reinstall.

Defects found on the device and fixed in this PR:

| Defect | Fix |
|---|---|
| QR 404 (`ticket_qr_unavailable`) showed "Билет не найден" although the ticket exists | specific message for that code |
| Package title truncated by the price pill; packages hidden under the floating CTA | title wraps, price below, packages moved above "how it works" |
| Drawer was a blurred glass panel with mixed RU/KK labels | solid brand drawer, logo header, all labels in both languages |
| Settings: black dividers and a near-black switch | hairline dividers, branded switch and checkbox (theme) |
| Ticket detail card off-brand | violet header like the list stubs |
| Status-bar clock white on light onboarding pages | global theme-based status-bar style, violet pages override |
| "через 1 дней", "Email: Не указана", developer-style empty text on Promotions | plural helper, wording fixed |
| Stale branch seed could show Shymkent, "3000 кв.м", a phone number before the API answers | see below |

Branch seed: `SelectedBranchController` started from `branch_seed_data.dart` in every build. It now starts from a neutral
placeholder (`BranchOptionPlaceholder.unresolved`, no address, hours, phone, area or facilities) unless the build allows
development fixtures. Real branch facts come only from the API. The unused `_TrustBlock` ("3 000 м²", "12+ лет",
"в Шымкенте") was deleted. Seed repositories are not wired into production DI (checked).

## Dev login (debug only)

See `mobile_app/README.md`. Gate: debug build + `MOBILE_DEV_LOGIN_ENABLED` + `MOBILE_APP_ENV=development` + http loopback API host;
the backend adds `APP_ENV`, `DEV_LOGIN_ENABLED` and an allowed CIDR. One-time credential, hash-only, single attempt, TTL
5 min (max 15), same `MobileSession`, refresh and logout. No SMS bypass, no stored phone or password.

| Check | Evidence |
|---|---|
| Success | `POST /auth/dev-login` 200 on the device and with curl; Home shows the synthetic family |
| Replay | second use of the same credential returns `401 dev_login_invalid` |
| Expired / wrong phone / unknown | backend `app.tests.test_dev_login` (4 tests, passing): expired, wrong phone and unknown credential all fail; no user is created |
| Production / staging refusal | `validate_runtime_configuration` with `APP_ENV=production` or `staging` and `DEV_LOGIN_ENABLED=true` raises "allowed only in development and test" |
| Client refusal | `AppEnvironment.evaluateDevLoginAvailability` unit tests: release, no flag, production/staging env, https or non-loopback host all return false |
| Release builds | Android release `libapp.so` (3 ABIs) contains no `dev-login`, `Dev-вход`, `issue_dev_login` or `loginWithDevCredential` strings; positive controls (`clerk/exchange`, `auth/logout`, Cyrillic "Продолжить с Google") are present |
| Session restore | reinstall, cold launch lands on Home; `/auth/current-user` and `/me` return 200 |
| Logout | `POST /auth/logout` 204, session revoked in the database, app returns to the auth screen |

Why the auth screen has no phone login: commit `e0a1e47` ("enable production Clerk social sign-in") made Clerk Google/Apple the only
production identity bootstrap. `backend/README.md` states email/password and local OTP are development/test compatibility paths rejected in deployed
environments, and `PHONE_OTP_PROVIDER_V1.md` says production phone OTP stays disabled until an SMS provider is contracted. The OTP UI
(`email_auth_gate_page.dart`) exists but is not referenced from `lib`. It is intentional, not an omission. Nothing was changed there.

Known debug-only artifact: `MobileAuthSessionStorage` uses a 100 ms Keychain read timeout in debug builds (2 s otherwise), so after a cold start the
first Home requests can show "sign in" error states until Retry. Not touched.

## Verification

| Check | Result |
|---|---|
| `flutter analyze lib test` | clean |
| `flutter test` | 303 passed (incl. mascot pose renders) |
| Layout sweep | 13 screens x RU/KK x 100%/130% text: no overflow |
| iOS Simulator (iPhone 17 Pro Max, iOS 26.5, debug) | signed-in walk-through above, plus auth at normal and extra-large text |
| iOS release build (`--release --no-codesign`) | built (earlier iteration, before the dev-login commit) |
| Android debug and release APK | built (release signed with a throwaway local key only to prove the compile) |
| Android emulator / visual check | NOT DONE (no emulator) |
| Real Google/Apple sign-in | NOT DONE (needs real accounts) |
| Kazakh wording | NOT REVIEWED by a native speaker, see `L10N_REVIEW.md` |

Screenshot tests (`test/screenshots/`) render in the test harness with the bundled fonts; they are not device captures.

## Known issues and follow-ups

- Kazakh coverage is partial: `L10N_REVIEW.md` lists the 123 new KK pairs, the 69 pre-existing ones and the untranslated Russian literals (about 580).
- Home has no "open now" pill like the site: no opening-hours data source in the app.
- A black frame appeared once on the first launch after install (Clerk SDK startup). Not reproduced afterwards.
- Dark theme is derived, not a site design.
- The Mononyxx demo page was not readable (JS only); the site is the reference.
