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
- `bb_brand.dart`: `BBLogo`, `BBMascot` (5 poses), `BBWave`, `BBBurst`, `BBUnderline`, `BBHeroSlab`,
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

## Verification

| Check | Result |
|---|---|
| `flutter analyze lib test` | clean |
| `flutter test` | 277 passed (original suite + screenshot and layout sweep tests) |
| Layout sweep | 13 screens x RU/KK x 100%/130% text: no overflow |
| iOS Simulator (iPhone 17 Pro Max, iOS 26.5, debug) | launch, splash, auth gate at normal and extra-large text |
| iOS release build (`--release --no-codesign`) | built (earlier iteration) |
| Android debug APK | built. It was broken on main (`launch_background.xml` used an invalid colour drawable); fixed here |
| Android release APK | built, signed with a throwaway local key only to prove the release compile (the project refuses release builds without real signing config) |
| Android emulator / visual check | NOT DONE (no emulator) |
| Signed-in screens on a device | NOT DONE (needs a real Google/Apple sign-in). Rendered with widget tests and fakes |

Screenshot tests (`test/screenshots/`) render in the test harness with the bundled fonts; they are not device captures.

## Known issues and follow-ups

- Default branch seed (`branch_seed_data.dart`, Shymkent, "3000 кв.м", "Безлимитный парк") is stale versus the site (Almaty) and can show
  before the API answers. Seed repositories are not wired into production DI. Needs a product decision.
- Home has no "open now" pill like the site: no opening-hours data source in the app.
- A black frame appeared once on the first launch after install (Clerk SDK startup). Not reproduced afterwards.
- Dark theme is derived, not a site design.
- The Mononyxx demo page was not readable (JS only); the site is the reference.
