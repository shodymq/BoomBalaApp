import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

import 'bb_motion.dart';

/// A short confetti pop that is confined by construction to a "safe zone"
/// of [child] (the right [zoneFraction] of its width, where the mascot sits).
/// Particles are clipped to that zone, so they can never cross the title,
/// body text, details card or CTA that live outside it.
///
/// * Plays once, ~[BBMotion.celebrate], and never blocks input (IgnorePointer).
/// * Skipped entirely when the system asks for Reduce Motion.
/// * Call it only after the backend has confirmed the result.
class BBCelebrationBurst extends StatefulWidget {
  const BBCelebrationBurst({
    super.key,
    required this.child,
    this.zoneFraction = 0.38,
    this.colors = const [
      Color(0xFFFFC60A),
      Color(0xFFFF7A1A),
      Color(0xFFD8C7FF),
      Color(0xFF7A3FE0),
      Color(0xFFFFFFFF),
    ],
  });

  final Widget child;
  final double zoneFraction;
  final List<Color> colors;

  @override
  State<BBCelebrationBurst> createState() => _BBCelebrationBurstState();
}

class _BBCelebrationBurstState extends State<BBCelebrationBurst> {
  late final ConfettiController _controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = ConfettiController(duration: BBMotion.celebrate);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started && !BBMotion.reduced(context)) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.play();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      // Pass the parent's constraints through so the child lays out exactly
      // as it would without the burst (a loose Stack would shrink it).
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (!BBMotion.reduced(context))
          Positioned.fill(
            child: IgnorePointer(
              child: LayoutBuilder(
                builder: (context, box) => Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: box.maxWidth * widget.zoneFraction,
                    height: box.maxHeight,
                    child: ClipRect(
                      child: Align(
                        alignment: const Alignment(0, -0.2),
                        child: ConfettiWidget(
                          confettiController: _controller,
                          blastDirection: -math.pi / 2,
                          blastDirectionality: BlastDirectionality.explosive,
                          emissionFrequency: 0.08,
                          numberOfParticles: 10,
                          maxBlastForce: 14,
                          minBlastForce: 6,
                          gravity: 0.35,
                          shouldLoop: false,
                          colors: widget.colors,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
