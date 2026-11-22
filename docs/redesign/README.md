# Boom Bala mobile redesign: one brand, two interfaces

The app now follows the visual language of https://boombala.kz (source: `shodymq/boombala`
PR #68 head `5d85e36`, read only). Visual language only: no prices, package names or copy were
imported from the site. Data still comes from the existing app APIs.

![before / app / site](screens/compare_before_app_site.png)

Left: app before (coral on cream, system font fallback). Middle: app now (iPhone 17 Pro Max
simulator). Right: boombala.kz at phone width.

## Design tokens (Flutter)

| Area | Where | Value |
|---|---|---|
| Palette | `lib/core/design_system/sk_color_scheme.dart` (`SKColors`) | paper `#FBF9FF`, ink `#1D1236`, muted `#5C5075`, line `#E7DFF7`, grape 50..900 (brand `#4D1BA3`), sun `#FFC60A` (+ edge `#B98600`), lava `#FF7A1A` |
| Semantic scheme | `SKColorScheme.light()/dark()` | `cta`, `accent`, `sun`, `slab`, `onSlab`, `hairline`... Dark is derived from grape-900 (the site is light only) |
| Type | `sk_design_tokens.dart` (`SKTextStyles`) | Nunito 900/800 for display, buttons, nav, prices; Onest for body. Both are Cyrillic capable |
| Fonts | `google_fonts/` (bundled, OFL) | Nunito ExtraBold/Black, Onest Regular/SemiBold; no runtime download |
| Radius | `SKRadius` | md 16, lg 24 (cards), xl 32 (hero, sheets), pill |
| Shadows | `SKShadows` | `soft` (site `--shadow-soft`), hard bottom edges for buttons |
| Legacy aliases | `foundations/sk_tokens.dart` (`SK.*`) | remapped to the same palette |

## Components

- `PrimaryButton` / `SecondaryButton` / `BBPillButton`: 56 px pills, 5 px hard bottom edge that
  collapses 3 px on press. Variants: primary (violet), accent (yellow), outline.
- `GlassBottomNav`: solid paper bar, violet active pill + yellow underline, centre yellow QR
  button with edge. Text scale capped at 1.15 (fixed-height bar).
- `GlassAppBar` / `GlassIconButton`: paper bar with line border, round white buttons with a 2 px violet ring.
- `SolidCard`, `GlassContainer`: flat white surfaces with `soft` shadow (blur removed).
- `bb_brand.dart`: `BBLogo`, `BBMascot` (5 poses), `BBWave`, `BBBurst`, `BBUnderline`,
  `BBHeroSlab`, `BBSectionHeading`, `BBStatusPill`.
- Brand assets in `assets/brand/` (logo + mascot) copied from the site repo.

## Screens

| Screen | State |
|---|---|
| Splash, Auth gate | Redesigned. Verified on iPhone 17 Pro Max simulator |
| Home (new family, returning, checked in, active ticket, children, birthday, quick actions) | Redesigned. Verified in widget-test renders |
| Tickets (list, passes, empty, error) | Redesigned as ticket stubs. Verified in renders; detail screens inherit tokens only |
| Birthdays (hero, included, package cards, empty, CTA) | Redesigned. Verified at 100% and 160% text |
| Profile, Promotions, Menu, Contacts, Notifications, Branches, Requests form, Request history, Onboarding | Token and component pass only (colours, type, buttons, cards, app bar, nav). No bespoke layouts. Swept at 100% and 130% text with no overflow |

## Verification

| Check | Result |
|---|---|
| `flutter analyze lib test` | clean |
| `flutter test` | 240 passed (214 original + screenshot and sweep tests) |
| iOS Simulator (iPhone 17 Pro Max, iOS 26.5, debug) | launch, splash, auth gate verified with screenshots |
| iOS release build (`--release --no-codesign`) | built |
| Android emulator / Android build | UNVERIFIED (no emulator in this environment, no Android build run) |
| Signed-in screens on simulator | UNVERIFIED: needs a real Google/Apple sign-in, not done. Rendered with widget tests and fakes instead |
| Kazakh strings | UNVERIFIED (Russian checked; Kazakh letters in the bundled fonts not checked) |
| Navigation and auth regression | covered by the existing tests (all pass) |

Screenshot tests (`test/screenshots/`) render pages in the test harness with the bundled fonts; they
are not device captures. Output goes to `SHOT_DIR` (default `/tmp/bb_shots`).

## Known issues and follow-ups

- `BirthdaysPage` still contains hard-coded copy from before this work (comparison block names
  WOW/STAR/MAGIC PARTY, "3000 м²"). It may not match the packages prepared in PR #68; it needs a
  product decision and API-sourced data. Not changed here.
- Home has no "open now" status pill like the site: the app has no opening-hours data source.
- A black frame appeared once during the first launch after install (Clerk SDK startup), before the brand splash. Not reproduced afterwards.
- Unused legacy images in `assets/images/` can be removed once product confirms.
- Dark theme is a derived variant, not a site design.
- Mononyxx demo page was not readable (JS only); the site is the reference.
