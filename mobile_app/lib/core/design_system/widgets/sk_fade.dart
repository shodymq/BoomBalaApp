import 'package:flutter/material.dart';

import '../motion/bb_motion.dart';

class SkFade extends StatelessWidget {
  const SkFade({
    super.key,
    required this.child,
    this.delayMs = 0,
  });

  final Widget child;
  final int delayMs;

  @override
  Widget build(BuildContext context) {
    final reduced = BBMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      // Was 550 ms + delay: past the Doherty threshold. Now 240 ms, capped.
      duration: reduced
          ? BBMotion.reducedFade
          : BBMotion.reveal + Duration(milliseconds: delayMs.clamp(0, 240)),
      curve: BBMotion.standard,
      builder: (_, t, __) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, reduced ? 0 : (1 - t) * 12),
          child: child,
        ),
      ),
    );
  }
}
