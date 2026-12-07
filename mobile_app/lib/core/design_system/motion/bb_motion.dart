import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Boom Bala motion system: one place for durations, curves, springs,
/// haptics and the Reduce Motion rule. See docs/redesign/MOTION_SYSTEM.md.
///
/// Rules:
/// * Feedback starts on pointer-down (press), never on release.
/// * Everything a user can touch is interruptible: implicit animations and
///   controllers retarget from the current value; nothing locks input.
/// * With system Reduce Motion on, travel/scale/overshoot are removed and
///   state changes become short cross-fades.
abstract final class BBMotion {
  // Durations (guides; verified on device).
  static const Duration press = Duration(milliseconds: 110);
  static const Duration state = Duration(milliseconds: 200);
  static const Duration reveal = Duration(milliseconds: 240);
  static const Duration sheetIn = Duration(milliseconds: 300);
  static const Duration sheetOut = Duration(milliseconds: 220);
  static const Duration page = Duration(milliseconds: 300);
  static const Duration tabSwitch = Duration(milliseconds: 160);
  static const Duration celebrate = Duration(milliseconds: 700);
  static const Duration reducedFade = Duration(milliseconds: 120);

  /// Max total stagger so late items never wait (Doherty threshold, 400 ms).
  static const Duration staggerStep = Duration(milliseconds: 40);
  static const int staggerMaxItems = 6;

  // Curves.
  /// Snappy deceleration, ~CSS cubic-bezier(.2,.8,.2,1). Enter / state change.
  static const Curve standard = Cubic(0.2, 0.8, 0.2, 1.0);

  /// Slow-in for things leaving.
  static const Curve exit = Cubic(0.4, 0.0, 1.0, 1.0);

  /// Press down, instant response.
  static const Curve pressDown = Curves.easeOut;

  // Springs (damping ratio 1.0 default; bounce only for momentum).
  static const SpringDescription settle = SpringDescription(
    mass: 1,
    stiffness: 400,
    damping: 40, // critically damped (2*sqrt(k*m)=40)
  );
  static const SpringDescription gentleBounce = SpringDescription(
    mass: 1,
    stiffness: 400,
    damping: 32, // ratio 0.8, only after a flick
  );

  // Scale for press feedback.
  static const double pressScale = 0.97;

  /// True when the system asks for reduced motion.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Duration that collapses to a short cross-fade under Reduce Motion.
  static Duration adapt(BuildContext context, Duration d) =>
      reduced(context) ? reducedFade : d;

  /// Stagger delay for list item [index]; capped so the last item still
  /// appears within ~240 ms of the first.
  static Duration stagger(int index) {
    final i = index.clamp(0, staggerMaxItems);
    return staggerStep * i;
  }
}

/// Haptics wrapper: reserved for meaningful moments (selection, confirm,
/// success). Never on scroll or passive state.
abstract final class BBHaptics {
  static void selection() => HapticFeedback.selectionClick();
  static void tap() => HapticFeedback.lightImpact();
  static void success() => HapticFeedback.mediumImpact();
  static void error() => HapticFeedback.heavyImpact();
}

/// Runs a decorative looping [controller] only when Reduce Motion is off;
/// with Reduce Motion on it stops on a fixed frame.
void syncLoopWithReduceMotion(AnimationController controller, bool reduced) {
  if (reduced) {
    if (controller.isAnimating) controller.stop();
    controller.value = 0.5;
  } else if (!controller.isAnimating) {
    controller.repeat();
  }
}
