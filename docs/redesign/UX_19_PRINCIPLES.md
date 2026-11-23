# UX excellence: the 19 principles applied to Boom Bala

Scope: the Flutter app in PR #48. No new images, no backend, auth or payment changes. Boom Bala is a parent app: buy or open a
ticket, show the QR, send a birthday request, manage children, read offers. Motion is only allowed if it makes one of those faster,
clearer or more reassuring. A principle that would add decoration was rejected for that screen and the reason is written down.

## Sources and limits

- Apple Human Interface Guidelines, [Motion](https://developer.apple.com/design/human-interface-guidelines/motion): motion must be optional and
  must not be the only carrier of information; supplement it with haptics.
- Apple, [Reduced Motion evaluation criteria](https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria/):
  change or remove multi-axis motion, spinning and depth effects; keep a short fade when motion carries meaning.
- Apple WWDC18 [Designing Fluid Interfaces](https://developer.apple.com/videos/play/wwdc2018/803/) and WWDC19 [Designing Audio-Haptic Experiences](https://developer.apple.com/videos/play/wwdc2019/810/)
  (through the `apple-design` skill): respond on touch-down, interruptible motion, critically damped springs by default, haptics only for meaningful moments.
- [Laws of UX](https://lawsofux.com/): Doherty Threshold, Fitts's Law, Hick's Law, Von Restorff Effect, Peak-End Rule.
- Skills read this session: `design:design-critique`, `design:design-system`, `design-taste-frontend-v1`, `apple-design`, `design:accessibility-review`.
  Limit: `apple-design` is written for the web (CSS, Pointer Events); its rules were translated to Flutter by hand, not copied. The Disney
  animation principles (exaggeration, squash and stretch, arcs, follow-through, secondary action, solid drawing, timing) have no single
  Apple source; they are judged on their own merit here.

## Audit summary (before this change)

| Area | Finding |
|---|---|
| Tokens | Three unrelated sets (`SKMotion`, `starKids*` constants, hard-coded `Duration(milliseconds: N)` in about 15 widgets) |
| Reduce Motion | Not read anywhere. Reveal, switcher, confetti and page transitions ignored it |
| Success | Confetti: 30 particles for 3 s over the whole screen, crossing the title, the details card and the CTA |
| Press | `StarKidsPressEffect` used `Curves.elasticOut` for 380 ms (wobble on a frequent action); other buttons 110-180 ms, all on pointer-down (good) |
| Tab switch | Home / Tickets / Birthdays / Profile used the drill-down Cupertino slide, as if each tab were a child of the previous one |
| Bottom sheets | The sheet slid and its content was also faded and slid again (double motion) |
| Entrance | `SkFade` 550 ms + delay: slower than the 400 ms Doherty threshold. Stagger unbounded |
| Haptics | Only segment and guest stepper |
| QR | Not animated (kept that way on purpose) |

## The 19 principles

Legend: **Applied**, **Partly**, **Rejected**. Code paths are under `mobile_app/lib` unless stated.

| # | Principle | Mechanism | Boom Bala problem | Where | Decision | What changed in Flutter | How it is checked | Risk |
|---|---|---|---|---|---|---|---|---|
| 1 | Exaggeration | Push a motion past realistic to make the intent legible | Parents need calm, not cartoon | Success only | **Partly** | The Boom celebrate pose is the exaggerated element; the burst is small (10 particles, 0.7 s). No exaggeration on forms, tickets, QR | Device frames `motion_after_success_confetti_frames.png` | Overdone motion reads as childish and slows tasks |
| 2 | Origin awareness | Things appear from and return to where they came from | Tab switch looked like a push; confetti came from nowhere | Navigation, success | **Applied** | `buildBBTabRoute` (fade in place for sibling tabs); drill-downs keep Cupertino push with edge-swipe back; sheets from the bottom; burst emitted at Boom | Device video `video/tabs_after.mp4` | Fade without spatial cue on deep jumps |
| 3 | Staggering | Offset delays so groups read as a sequence | List screens popped in at once or too slowly | Home, lists | **Partly** | `BBMotion.stagger`, `starKidsStaggerDelay` capped at 6 steps x 40 ms (240 ms total); `SkFade` 550 ms to 240 ms | `test/design_system/bb_motion_test.dart` | Long stagger delays the first useful content |
| 4 | Squash and stretch | Deform to suggest mass | Only applicable to the mascot, but stretching a bitmap fakes joints | Mascot | **Rejected** | Removed `elasticOut` wobble from `StarKidsPressEffect`; Boom images are never scaled non-uniformly | Review | Stretched PNG looks cheap |
| 5 | Rubber banding | Resistance past an edge | Scroll edges | All lists | **Rejected (platform)** | None: iOS scroll physics already rubber-bands; no custom drag surfaces exist | n/a | Custom physics would fight the OS |
| 6 | Doherty threshold | Feedback under ~400 ms keeps flow | Slow fades, late feedback | Press, entrance, success | **Applied** | Press 110 ms on pointer-down; entrances 240 ms; max stagger 240 ms; success view is built only after the backend answers (no optimistic confirmation) | Device: forms to success; `BBMotion` tokens | Faster is not always better for state changes users must notice |
| 7 | Anticipation | A small counter-move before the main action | Buttons feel dead | Buttons | **Partly** | The press-down scale (0.97) and hard-edge collapse are the only anticipation; no wind-ups | Visual | Wind-ups add latency |
| 8 | Fitts's law | Big, near targets are quick | Primary CTA reach | Forms, Home, success | **Applied earlier; no change now** | 56 px full-width pill CTAs, bottom-docked "Отправить заявку", 44+ pt icon buttons, nav items | Device screenshots at normal and 130 % text | Floating CTA can cover content (known, see issues) |
| 9 | Slow in, slow out | Ease at both ends | Linear or mismatched curves | All | **Applied** | `BBMotion.standard` (decelerate) for enter, `BBMotion.exit` for leave, `pressDown` for touch | Code | Wrong direction makes exits feel sluggish |
| 10 | Hick's law | Fewer equal choices decide faster | Home and success offer many actions | Home, success | **Rejected for this pass** | Not a motion problem; hierarchy was already set in the redesign (one violet or yellow primary per screen) | Audit | n/a |
| 11 | Follow-through | Parts settle after the main move | Bounce on cards | Cards, sheets | **Rejected** | Critically damped everywhere; the only settle is confetti gravity | Review | Overshoot on frequent actions is noise |
| 12 | Arcs | Natural paths are curved | Linear slides | Confetti | **Partly** | Confetti follows ballistic arcs by design; UI slides stay straight (short travel, arcs would be invisible) | Frames | n/a |
| 13 | Von Restorff | The odd one out is remembered | Two accents per screen would dilute CTA | All | **Applied earlier; protected now** | One yellow or violet CTA per screen; the burst is confined so it cannot compete with the CTA | `bb_motion_test` zone test | Too many accents |
| 14 | Timing | Duration carries weight | Inconsistent 110/120/180/220/300/550 ms | All | **Applied** | Token set: press 110, state 200, reveal 240, tab 160, sheet in 300 / out 220, page 300, celebrate 700, reduced fade 120 | `MOTION_SYSTEM.md` | Values are guides, tuned on iPhone Simulator only |
| 15 | Interruptible motion | Any motion can be redirected | Locked transitions | Buttons, tabs, sheets | **Applied** | Implicit animations and controllers retarget from the current value; confetti never blocks input (`IgnorePointer`); route swipe-back stays native. Rapid tab taps are coalesced: the last tapped tab opens when the current 160 ms fade ends (`RootTabCoordinator`); stack never grows | Device: 5 rapid tab taps ended on a stable screen | The 160 ms tab guard drops a fast second tap |
| 16 | Secondary action | A supporting motion reinforcing the main one | Success feels flat | Success | **Applied (haptic + burst)** | `BBHaptics.success()` plus the contained burst accompany the Boom header; none on QR, tickets, payments | Code | Haptic overuse |
| 17 | Solid drawing | Keep volume and form consistent | Distorting a painted character | Mascot | **Applied (as a constraint)** | Uniform scale only; no mascot rotation or stretch | Review | n/a |
| 18 | Frequency of use | Frequent actions get the least motion | Tab switch and buttons are used constantly | Nav, buttons | **Applied** | Tab 160 ms fade, no stagger on tab roots, press 110 ms; the celebration (rare) is the only long motion | Timings | n/a |
| 19 | Peak-end rule | People remember the peak and the end | The request submit is the emotional peak | Success | **Applied** | Success = Boom `celebrate` + 0.7 s burst + haptic at the peak; the end is a calm screen with the request number, next step and "На главную" | Device video `video/success_after.mp4` | A fake peak before backend confirmation (prevented: only after the response) |

## Screen audit

| Screen | UX problem | Solution | Priority | Test | Result |
|---|---|---|---|---|---|
| Success (request) | Confetti crossed text and CTA; no tactile confirmation | Confetti confined to the Boom zone, 0.7 s, none under Reduce Motion; success haptic | P0 | Widget zone test, device frames | Pass on device; Reduce Motion on device **not verified** (see below) |
| Navigation | Tabs slid like drill-downs | Cross-fade 160 ms for sibling roots, selection haptic | P1 | Device video, rapid taps | Pass |
| Bottom sheets | Double motion | One route animation with token durations | P1 | Code review; not exercised on every sheet | Partly verified |
| All entrances | 550 ms fade, unbounded stagger | 240 ms, capped stagger, no travel under Reduce Motion | P0 | Widget test | Pass (unit) |
| Buttons | Wobbly press in one widget, five different durations | One press token, no overshoot | P0 | Code review | Pass |
| Tickets / QR | Must stay still | Not animated | P0 | Review | Pass |
| Profile, Promotions, Onboarding, Home | No new problems found that motion would fix | No change (rejected) | n/a | Audit | n/a |

## Before and after for the key flows

No user timing data exists, so no improvement is claimed. Hypotheses to measure later with analytics:

| Flow | Change here | Hypothesis | Future measurement |
|---|---|---|---|
| Find the active ticket | Faster, non-sliding tab switch | Slightly lower perceived load on Home to Tickets | Time from tap to first ticket paint |
| Open QR | None (kept still) | Unchanged | n/a |
| Choose a package | None | Unchanged | n/a |
| Send a birthday request | Haptic + contained burst at the confirmed result | Clearer "it worked" with no accidental taps on covered text | Rate of repeat submits and "Мои заявки" visits within 1 minute |
| Go to the family profile | Cross-fade | Neutral | Tab dwell time |

## Not done / limits

- **Frame timings:** Flutter profile mode does not run on the iOS Simulator and there is no Android emulator here, so no frame-time numbers were captured. 60 FPS is **not** claimed.
- **Reduce Motion on device:** writing the Simulator accessibility default did not change what Flutter reads (the burst still played), so the behaviour is proven only by widget tests (`disableAnimations: true`).
- Kazakh strings were not touched (native review pending).

## Follow-up fixes (polish)

| Issue | Fix | Evidence |
|---|---|---|
| Rapid tab taps dropped during the 160 ms fade | `RootTabCoordinator`: last intent wins, one queued switch, always `pushReplacementNamed` | `test/app/root_tab_coordinator_test.dart`; device: 10 rapid taps across Home/Tickets/Birthdays/Profile ended on the last tab, stack intact (`video/tabs_fixed.mp4`) |
| Floating yellow CTA covered the last package card and text | CTA docked in the layout under the scrollable list (no `extendBody`, no overlay, no font change) | Device RU normal and accessibility-large text; widget renders RU/KK at 100 % and 130 % (`screens/birthdays_cta_docked_ru_kk_x100_x130.png`, `video/cta_fixed.mp4`) |
| Debug Keychain read timeout 100 ms: first requests after a cold start showed sign-in errors | Cause: the 100 ms timeout was applied to every debug build, so a slow first Keychain read returned "no session". Now the short timeout applies only under `flutter test`; debug and release use 2 s. A timeout still never deletes the stored session | Device: two cold launches after the change went straight to Home (before: error cards until Retry). Release path unchanged, no security setting weakened |

## Review fixes F1 / F2

| Finding | Fix | Evidence |
|---|---|---|
| F1 keyboard covered the submit CTA (`star_kids_bottom_cta_bar.dart`) | Bar padding = `max(safe-area bottom, keyboard inset)`; Scaffold sizes the body by `max(inset, bar height)`, so the inset is not applied twice; no extra animation layered on the system keyboard animation | `test/design_system/bottom_cta_bar_keyboard_test.dart` (390x844 and 320x568, text 1.0-2.0, open/close, no overflow; fails on the old code). Device with the real software keyboard: `screens/f1_keyboard_open_cta_visible.png`, `f1_keyboard_phone_cta_visible.png`; tapping the CTA with the keyboard up submitted/validated, entered values kept |
| F2 session saved without confirmation (`mobile_auth_session_storage.dart`, `api_mobile_auth_repository.dart`) | `saveSession` confirms (read-back after timeout/platform error, 2 bounded retries) or throws `SessionPersistenceException`; every auth path returns `Failure`; a rotated session that failed to persist stays in memory only and is re-persisted on the next read; old refresh token never reused; failed reads/deletes never erase the stored session; unconfirmed logout cannot resurrect it | `test/features/auth/data/session_persistence_test.dart` (17 tests: success, timeout landed/not landed, MissingPlugin, PlatformException, post-refresh failure, login failure, restore after refresh, logout after error, no false Success, no tokens in SharedPreferences) |

Remaining follow-ups (unchanged): F3-F7 from the review.

### F2 follow-up: stale refresh token (re-review High finding)

Root cause: `syncSession` trusted the session object its caller held, while the rotated session lived only in storage memory, so a second sync re-sent the rotated-out refresh token, got 401 and called `clearSession()`.

Fix (`mobile_auth_session_storage.dart`, `api_mobile_auth_repository.dart`): storage is the single in-process source of truth (`resolveCurrent`); refresh/sync always use the newest session, return `Failure` for a logged-out or different-account caller, and never send a rotated-out token. Concurrent refreshes with one token share one request (single flight). Logout and a new sign-in bump an `epoch`; any save started under an older epoch is undone and discarded (`SessionSupersededException`). A failed first login retains nothing; a failed refresh save is retained in memory only and re-persisted on the next read. A 401 only ends the session if that token is still the current one.

Tests: `test/features/auth/data/stale_refresh_token_test.dart` (the exact old/new/hang/second-sync sequence, in-process continuation, logout with pending rotation, logout and re-login during an in-flight refresh, failed first login, cold start, final storage failure, concurrent refresh, controller timeout).
