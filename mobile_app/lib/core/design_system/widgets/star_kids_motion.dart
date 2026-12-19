import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../motion/bb_motion.dart';

const starKidsPageTransitionDuration = BBMotion.page;
const starKidsMotionDuration = BBMotion.reveal;
const starKidsPressMotionDuration = BBMotion.press;
const starKidsMotionOffset = Offset(0, 0.04);

Duration starKidsStaggerDelay(int index, {int initialMs = 0, int stepMs = 40}) {
  // Capped: item 7+ appears with item 6 so nothing waits >~240 ms.
  final i = index.clamp(0, BBMotion.staggerMaxItems);
  return Duration(milliseconds: initialMs + (i * stepMs));
}

Route<T> buildStarKidsPageRoute<T>({
  required Widget page,
  required RouteSettings settings,
}) {
  return CupertinoPageRoute<T>(
    settings: settings,
    builder: (_) => page,
  );
}

/// Sibling root destinations (Home / Tickets / Birthdays / Profile) are on
/// the same level, so switching between them cross-fades in place instead of
/// sliding like a drill-down push (origin awareness). Drill-downs keep the
/// native Cupertino push with its interruptible edge-swipe back.
Route<T> buildBBTabRoute<T>({
  required Widget page,
  required RouteSettings settings,
}) {
  return PageRouteBuilder<T>(
    settings: settings,
    transitionDuration: BBMotion.tabSwitch,
    reverseTransitionDuration: BBMotion.tabSwitch,
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, animation, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: BBMotion.standard),
      child: child,
    ),
  );
}

Future<T?> showStarKidsModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  Color? backgroundColor,
  ShapeBorder? shape,
  Clip? clipBehavior,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    backgroundColor: backgroundColor,
    shape: shape,
    clipBehavior: clipBehavior,
    // The route already slides the sheet; do not stack a second reveal on
    // its content. Tokens keep open/close consistent; Reduce Motion fades.
    sheetAnimationStyle: BBMotion.reduced(context)
        ? const AnimationStyle(
            duration: BBMotion.reducedFade,
            reverseDuration: BBMotion.reducedFade,
          )
        : const AnimationStyle(
            duration: BBMotion.sheetIn,
            reverseDuration: BBMotion.sheetOut,
            curve: BBMotion.standard,
            reverseCurve: BBMotion.exit,
          ),
    builder: builder,
  );
}

class StarKidsReveal extends StatefulWidget {
  const StarKidsReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = starKidsMotionDuration,
    this.curve = Curves.easeOutCubic,
    this.beginOffset = starKidsMotionOffset,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final Curve curve;
  final Offset beginOffset;

  @override
  State<StarKidsReveal> createState() => _StarKidsRevealState();
}

class _StarKidsRevealState extends State<StarKidsReveal> {
  Timer? _timer;
  var _isVisible = false;

  @override
  void initState() {
    super.initState();
    _scheduleReveal();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _scheduleReveal() {
    if (widget.delay == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }

        setState(() {
          _isVisible = true;
        });
      });
      return;
    }

    _timer = Timer(widget.delay, () {
      if (!mounted) {
        return;
      }

      setState(() {
        _isVisible = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    // Reduce Motion: no travel, a short cross-fade only.
    final reduced = BBMotion.reduced(context);
    return AnimatedOpacity(
      duration: reduced ? BBMotion.reducedFade : widget.duration,
      curve: widget.curve,
      opacity: _isVisible ? 1 : 0,
      child: AnimatedSlide(
        duration: reduced ? Duration.zero : widget.duration,
        curve: widget.curve,
        offset: (_isVisible || reduced) ? Offset.zero : widget.beginOffset,
        child: widget.child,
      ),
    );
  }
}

class StarKidsContentSwitcher extends StatelessWidget {
  const StarKidsContentSwitcher({
    super.key,
    required this.child,
    this.duration = starKidsMotionDuration,
    this.beginOffset = starKidsMotionOffset,
  });

  final Widget child;
  final Duration duration;
  final Offset beginOffset;

  @override
  Widget build(BuildContext context) {
    final reduced = BBMotion.reduced(context);
    return AnimatedSwitcher(
      duration: reduced ? BBMotion.reducedFade : duration,
      switchInCurve: BBMotion.standard,
      switchOutCurve: BBMotion.exit,
      transitionBuilder: (child, animation) {
        final transition = CurvedAnimation(
          parent: animation,
          curve: BBMotion.standard,
          reverseCurve: BBMotion.exit,
        );
        if (reduced) return FadeTransition(opacity: transition, child: child);

        return FadeTransition(
          opacity: transition,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: beginOffset,
              end: Offset.zero,
            ).animate(transition),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Press effect: responds on pointer-down, returns without overshoot.
class StarKidsPressEffect extends StatefulWidget {
  const StarKidsPressEffect({
    super.key,
    required this.child,
    this.enabled = true,
  });

  final Widget child;
  final bool enabled;

  @override
  State<StarKidsPressEffect> createState() => _StarKidsPressEffectState();
}

class _StarKidsPressEffectState extends State<StarKidsPressEffect>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: BBMotion.press,
      reverseDuration: const Duration(milliseconds: 180),
    );
    // Critically damped: a quick press and a clean return, no wobble.
    _scaleAnim = Tween<double>(begin: 1.0, end: BBMotion.pressScale).animate(
      CurvedAnimation(
        parent: _controller,
        curve: BBMotion.pressDown,
        reverseCurve: BBMotion.standard,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (!widget.enabled) return;
    if (pressed) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedBuilder(
        animation: _scaleAnim,
        builder: (context, child) => Transform.scale(
          scale: _scaleAnim.value,
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}
