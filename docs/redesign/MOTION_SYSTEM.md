# Boom Bala motion system

Single source: `mobile_app/lib/core/design_system/motion/bb_motion.dart` (`BBMotion`, `BBHaptics`) and `bb_celebration.dart`
(`BBCelebrationBurst`). Legacy names (`SKMotion`, `starKids*Duration`) now point at these. No new dependency (the `confetti`
package was already used).

## Tokens

| Token | Value | Use |
|---|---|---|
| `press` | 110 ms | Pointer-down feedback (buttons, cards, pills). Starts on touch-down, not release |
| `state` | 200 ms | Small state change (selection, toggle) |
| `reveal` | 240 ms | Entrance of a block (`StarKidsReveal`, `SkFade`) |
| `tabSwitch` | 160 ms | Cross-fade between sibling root screens |
| `sheetIn` / `sheetOut` | 300 / 220 ms | Modal bottom sheets (leaving is faster than entering) |
| `page` | 300 ms | Drill-down push (native Cupertino, edge-swipe back stays interruptible) |
| `celebrate` | 700 ms | Success burst (rare moments only) |
| `reducedFade` | 120 ms | Replacement for any travel under Reduce Motion |
| `staggerStep` x `staggerMaxItems` | 40 ms x 6 | Stagger never exceeds 240 ms |

Curves: `standard` = cubic(.2,.8,.2,1) for enter and state; `exit` = cubic(.4,0,1,1) for leaving; `pressDown` = easeOut.
Springs: `settle` (critically damped, default) and `gentleBounce` (ratio 0.8, only after a flick). No current screen uses a bounce.
Press scale: 0.97. Values are guides tuned on the iPhone 17 Pro Max Simulator, not on hardware.

## Components

| Component | Behaviour |
|---|---|
| `SkPressable`, `PrimaryButton`, `StarKidsPressEffect` | Token press, no overshoot, interruptible (implicit/controller retarget) |
| `buildBBTabRoute` + `AppRouter._tab` | Home, Tickets, Birthdays, Profile cross-fade in place. Request pages keep the push |
| `showStarKidsModalBottomSheet` | Token `AnimationStyle`; no second reveal on the content; fade under Reduce Motion |
| `StarKidsReveal`, `StarKidsContentSwitcher`, `SkFade` | Tokens; no translate under Reduce Motion; capped stagger |
| `BBCelebrationBurst` | Confetti confined to the right 38 % of its child (the mascot zone), clipped, `IgnorePointer`, once, skipped under Reduce Motion. Used by the success header |
| `BBHaptics` | `selection` (tab change; existing steppers), `success` (request confirmed). No haptics on scroll, QR or payments |

## Rules

1. Never show success before the backend responded. The success view is only built from the response.
2. Never animate the QR code.
3. Reduce Motion (`MediaQuery.disableAnimations`): no travel, no scale loops, no confetti; keep a 120 ms fade where motion carried meaning.
4. Nothing locks input. Overlays are `IgnorePointer`. Rapid taps retarget, they do not queue.
5. Frequent actions get the least motion; only rare, meaningful moments get a long one.

## Tests

`test/design_system/bb_motion_test.dart`: stagger cap, burst confined to the right zone and inert to pointer, no burst under Reduce
Motion, reveal without travel under Reduce Motion, and a regression test that the burst does not change its child's layout (a loose
`Stack` once pulled the mascot into the text column; found on the device, fixed with `StackFit.passthrough`).
