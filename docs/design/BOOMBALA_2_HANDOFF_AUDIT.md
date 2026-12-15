# BoomBala 2.0 — DESIGN HANDOFF AUDIT

Date: 2026-12-15. Branch `claude/boombala-2-redesign` (from RC `c340d4e`; `claude/closed-testing-rc`, `develop`, `main` untouched).
Source: Figma file `o1e8H1ZFj2BZ8GccfP5BJ8` read through Figma MCP.
Read: page list; page `00 Handoff` in full; page `01 Foundations` in full (primitives, semantic, typography, shadows, gradients);
the full structure (all frames, sizes, names) of `BoomBala 2.0 — Final` and `03 Screens · KZ`; variables of the Home frame;
screenshots of 4 key screens (methods, home, prices, family).
NOT read yet: `02 Components` variants/props in detail (only names), `Illustration System` page, `Page 1`, the structure of `04 Dark` and
`05 KZ Dark` (assumed identical to KZ, 67 frames each), Prototype flows (only the written description in Handoff), per-screen
design context (code/spacing) for any screen except Home variables. This audit is therefore a structural audit, not a pixel spec.

## 0. Release scope guard (applies to everything below)
Option A stays: phone + password (Auth V2), recovery key, session restore, consent, account deletion. OFF: Google, Apple, Clerk, WhatsApp/SMS OTP,
payments, loyalty/bonuses, push. Child profiles stay behind the approved server gates. Real API data only (Figma numbers are mock).
First Closed Testing is NOT blocked by this work; no merge/upload without independent acceptance and owner GO.

## 1. Figma screens
Pages: `00 Handoff`, `01 Foundations`, `02 Components`, `Page 1` (empty), `Illustration System`, `BoomBala 2.0 — Final` (RU light, 67 screen frames),
`03 Screens · KZ` (67), `04 Screens · Dark` (RU dark), `05 Screens · KZ Dark`. Total ≈ 268 screen frames; unique screens = 67 (x RU/KK x light/dark).
Frames are 390x844 (a few 390x1250/1370 long pages).

| Section | Screens |
|---|---|
| 03 Auth | splash, onboard1-3 (+ 3 "motion B" variants), language, welcome, methods, phone, sms, password, name (register), createpass, restore, success, waotp |
| 04 Home | guest home, user home, branches, branchdetail, promos, promodetail, notifications |
| 05 Tickets | tickets, prices (weekday), pricesWeekend, ticketdetail, qr, history, passes, passdetail, ticketSuccess |
| 06 Celebrations | party, packages, packagesWeekend, packageSuccess, happyDetail, packageDetail(STAR), boomDetail, partyDate, calculator, request (preview), whatsapp |
| 07 Family & Profile | profile, editProfile, family, addChild, child (example), editChild, loyalty, settings, support, exit dialog, delete dialog |
| 08 States | loading skeleton, empty, offline, servererror, autherror, saved |
| 09 Rooms | rooms, Roblox, Ice, Magic, Rapunzel |
| 02 Components | Button (Primary/Google/Apple/Phone submit), Navigation four tabs, color/typography samples; handoff also lists Chip, Stat tile, Icon tile, Room card, Sticky CTA |

## 2. Mapping Figma -> Flutter
(Folders under `mobile_app/lib/features`; routes in `app/router/app_routes.dart`.)

| Figma | Existing Flutter | Verdict |
|---|---|---|
| splash, onboard1-3, language, welcome | `onboarding`, `sk_splash_view`, settings language | restyle; onboarding collage motion is new |
| methods | `auth/.../phone_v2/phone_password_flow_page` gate | restyle; REMOVE Google/Apple/"without login" |
| phone, password, name, createpass, restore, success | `phone_v2` flow, `security` (recovery key) | restyle only; keep Auth V2 controllers |
| sms, waotp | none (OTP OFF) | do not build |
| guest home | none (no guest mode in RC) | do not build (conflict) |
| home | `home/presentation/pages/home_page.dart` | rebuild layout on existing controllers |
| branches, branchdetail | `branches`, `AppRoutes.branchSelection/branchDetails` | restyle |
| promos, promodetail | `promotions`, `AppRoutes.promotions/promotionDetail` | restyle |
| notifications | `notifications` | restyle |
| tickets, ticketdetail, qr, history, passes, passdetail | `tickets`, `passes`, `visits`, `customerQr` | restyle; "purchase" parts off |
| prices, pricesWeekend | `prices_rules` | restyle; weekday/weekend toggle only if API has both |
| party, packages, package details, partyDate, calculator | `birthdays` | restyle; static site content needs API (see 3) |
| request preview, whatsapp | `requests`, contacts | forms OFF in V1: WhatsApp/phone contact only |
| profile, editProfile | `profile` | restyle |
| family, addChild, child, editChild | `children` (+ server gates) | restyle; guardian consent screen missing in Figma |
| loyalty | `loyalty` | OFF in V1: hide |
| settings, support, exit, delete | `profile`, `security`, `account_deletion`, `contacts` | restyle; delete needs password re-entry (Auth V2) |
| loading/empty/offline/servererror/autherror/saved | per-feature states, `stable_future_builder`, `star_kids_logo_loader` | build shared state widgets |
| rooms + 4 room pages | none | new; content source needed |
| Navigation four tabs | `star_kids_root_navigation`, `glass_bottom_nav` (5 slots incl. QR) | Figma shows 5 incl. QR center: confirm |

## 3. Unfinished screens and missing states
1. No Figma screen for: recovery key shown once (FLAG_SECURE), login by account key, session ended / re-login, rate-limit countdown (429 Retry-After),
   change password, delete account with password re-entry, consent screen text/links, guardian consent for adding a child, network error on cold start with retry.
2. `autherror` and `servererror` exist but are generic; no field-level errors, no keyboard-open variants, no 375/430 width variants.
3. Success screens (ticketSuccess, packageSuccess, saved) are placeholders per handoff; ticketSuccess implies purchase (OFF).
4. Prices, package contents, rooms, hours are static website data in Figma: today's API provides branches, ticket items, promotions, birthday packages
   (name, price_from, highlights, image). Room list/descriptions, package "what's included" details, weekend price sets and hours need backend fields or
   stay as safe fallbacks. Needs Jarvis/owner decision.
5. Open questions listed by the designer: room descriptions, holiday calendar dates, working hours, success texts, package contents.
6. Typography contradiction in Handoff: "Rubik SemiBold" for headings AND "Rubik не использовать: нет кириллицы". Must be clarified with the designer
   (Rubik does ship Cyrillic; confirm Kazakh letters Ә Ғ Қ Ң Ө Ұ Ү Һ І render in the bundled file).
7. KK copy is unreviewed (handoff says needs native speaker); dark theme variants exist only as screens, light is the shipped default.
8. Layouts are absolutely positioned (not Auto Layout): spacing must be derived from tokens, not pixels.

## 4. Conflicts with Option A / release scope
| Figma element | Conflict | Action |
|---|---|---|
| methods: Google, Apple buttons; "Продолжить без входа" | social auth OFF; no guest mode | remove; gate is phone+password only |
| sms, waotp, "Button/Phone submit" with SMS | OTP OFF | do not implement; password flow only |
| Home: coin "200", "Бонусы" tile, loyalty screen | loyalty OFF | hide in 2.0. NOTE: the current RC still shows a bonus card/balance on Home and Profile; recommend hiding it in the RC too (owner decision) |
| "Купить билет", ticketSuccess, "Продолжить бронирование", packageSuccess | payments/purchase OFF | replace with "Цены и касса" (info) / contact actions |
| qr screen | real customer QR exists (profile/qr) | keep real QR, restyle only |
| request preview, partyDate, calculator | request forms OFF in V1 | calculator is informational; submit replaced by WhatsApp/call |
| delete dialog | needs password re-entry + Auth V2 deletion contract | keep existing flow, restyle |
| addChild | server gates + guardian consent contract pending (Jarvis) | keep gates; consent screen designed later |
| Mock values (prices 3000/4000 ₸, 60 000 ₸ pass, "200" bonuses) | must be real API data | bind to repositories |

## 5. Assets and design tokens
Tokens (Figma variables; use Semantic names, not hex): Primitives: purple 900-400/100/50, yellow 600-400/100, orange 600/500, neutrals (0, border, divider, ink, muted),
state success/info/error, room/*/a-b, pkg/*/a-b. Semantic: bg/screen #F4F2F8, bg/card #FFFFFF, bg/chip-active, bg/highlight, text/primary #231048,
text/secondary #6B6285, text/on-brand #FFFFFF, text/on-accent #2A0C63, text/brand #481B94, brand/primary #481B94, brand/primary-light/dark, brand/accent #FFC21A,
border/default|divider|selected, state/*. Light/Dark modes. Layout: space, radius. Shadows: Card (0,6,16,-2 #481B9417), Card-selected, Header, Sheet,
Screen, Button-yellow, Button-purple. Gradients: Primary, Primary-button, Yellow, Scene, Room/{Blocks,Ice,Magic,Rapunzel}, Package/{Happy,Boom}.
Text: Rubik SemiBold (Heading XL32/L28/M22/S18, Button L18/M16, Price XL32/L22), Nunito (Body L16/M14, Body Bold 14, Caption 12, Label Bold 13, Micro 10).
Existing code: `sk_color_scheme.dart` (grape/sun palette from the website, #4D1BA3 etc.), Nunito/Onest via `google_fonts/`, Fraunces/Geist bundled. Differences: new
purple #481B94, yellow #FFC21A, background #F4F2F8, Rubik not present, Shadows/gradients new.
Assets to export from Figma (PNG 1024/512, transparent): `icon3d/*` (about 38), `mascot/*` (5 HD poses), `scene/*` (8), `room/*` (+4), `package/*` (3), `brand/logo`,
onboarding photo collage (6 photos, source needed). Ignore `archive/*`. Existing assets: 12 brand webp mascots + 6 jpg. Need license/provenance check for the
collage photos (real children) and generated 3D art.
Localization: Figma has a Strings collection (RU/KK variable names = keys). Code today: inline `AppL10n.t(ru, kk)` (88 call sites). Plan: keep `t()` API, add keyed table.

## 6. Integration plan (stages; each stage = PR-sized, tests + Figma-vs-Flutter screenshots)
- S0 Foundations (no visible change by default): BB2 tokens (light/dark semantic), shadows, gradients, fonts (Rubik/Nunito bundled offline, license OFL), asset pipeline,
  shared widgets (button yellow/purple/outline, sticky CTA, chip, stat tile, icon tile, state screens). Feature flag `MOBILE_REDESIGN_V2` (default off) so RC behaviour is unchanged.
- S1 Shell + Home + Prices/Tickets/Branches/Promos/Notifications (read-only, real data).
- S2 Auth/Onboarding: restyle phone_v2 flow, onboarding collage, recovery key, rate-limit, errors. No controller changes.
- S3 Celebrations: packages, details, rooms, calculator (informational), WhatsApp/call actions; content gaps handled with API or neutral fallback.
- S4 Profile/Family/Settings/Support/Delete/Exit + global states (loading/empty/offline/error/saved).
- S5 KK + dark theme + font scaling + 375/430 widths + keyboard + safe areas; golden/screenshot comparison; independent acceptance.

## 7. Effort and risks
Estimate (one Flutter dev + design/backend answers): S0 3-4 d, S1 6-7 d, S2 6-7 d, S3 6-8 d, S4 6-7 d, S5 5-6 d = about 32-39 working days (6-8 weeks) incl. tests/QA.
If dark theme is deferred: minus ~4 d. Risks: (1) auth regressions while restyling — mitigate: no controller changes, existing auth/E2E tests as gate; (2) content gaps
(rooms/packages/hours) need backend or owner decisions; (3) KK text length and unreviewed copy; (4) absolute-positioned Figma -> token-based re-layout, not pixel copy;
(5) two designs coexisting under a flag doubles test surface until switch; (6) font/asset licensing; (7) store listing screenshots and RC copy must not mix old and new UI;
(8) scope creep from OFF features present in Figma; (9) the designer's page `Page 1` and Illustration System unread.

## 8. Decisions needed from owner/designer
1. Rubik vs Nunito headings (contradiction in handoff) and bundled font files incl. Kazakh glyph check.
2. Bottom navigation: 5 slots with center QR (matches RC) or Figma 4 tabs component?
3. Hide loyalty also in the RC? (user says OFF; RC currently displays it)
4. Dark theme in 2.0.0 or later; KK copy review owner.
5. Rooms/package content: API fields or static copy approved by owner.
6. Provenance of onboarding collage photos and 3D art.
