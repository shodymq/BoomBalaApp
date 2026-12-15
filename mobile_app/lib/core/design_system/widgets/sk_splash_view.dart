import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../motion/bb_motion.dart';
import '../sk_color_scheme.dart';
import '../sk_theme.dart';
import '../sk_design_tokens.dart';
import 'bb_brand.dart';

class SkSplashView extends StatefulWidget {
  const SkSplashView({
    super.key,
    this.slowHint,
    this.slowHintAfter = const Duration(seconds: 8),
  });

  final String? slowHint;
  final Duration slowHintAfter;

  @override
  State<SkSplashView> createState() => _SkSplashViewState();
}

class _SkSplashViewState extends State<SkSplashView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dotsController;
  Timer? _hintTimer;
  bool _showHint = false;

  @override
  void initState() {
    super.initState();
    _dotsController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400));
    if (widget.slowHint != null) {
      _hintTimer = Timer(widget.slowHintAfter, () {
        if (mounted) setState(() => _showHint = true);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncLoopWithReduceMotion(_dotsController, BBMotion.reduced(context));
  }

  @override
  void dispose() {
    _dotsController.dispose();
    _hintTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                SKColors.brandTop,
                SKColors.brandBottom,
                SKColors.brandDeep
              ],
            ),
          ),
          child: SafeArea(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BBLogo(height: 84),
                    const SizedBox(height: 24),
                    _GlassLoadingPill(controller: _dotsController),
                  ],
                ),
                if (_showHint && widget.slowHint != null)
                  Positioned(
                    left: 24,
                    right: 24,
                    bottom: 24,
                    child: Text(
                      widget.slowHint!,
                      key: const ValueKey('splash-slow-hint'),
                      textAlign: TextAlign.center,
                      style: SKTextStyles.body.copyWith(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassLoadingPill extends StatelessWidget {
  const _GlassLoadingPill({required this.controller});

  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;

    return Container(
      width: 84,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(SKRadius.pill),
        color: c.slabDeep,
      ),
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final phase = (controller.value - i * 0.22).clamp(0.0, 1.0);
            final pulse = math.sin(phase * math.pi).clamp(0.0, 1.0);
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Opacity(
                opacity: 0.3 + pulse * 0.7,
                child: Transform.scale(
                  scale: 0.85 + pulse * 0.15,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.sun,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
