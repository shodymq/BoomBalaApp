import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../motion/bb_motion.dart';
import '../sk_design_tokens.dart';
import '../sk_theme.dart';
import 'bb_brand.dart';

/// Branded splash/loading screen.
/// Background: c.bg (existing cream token — not changed).
/// Logo: StarKidsBrandLogo at 100 px — static, no spinner.
/// Loader: lightweight glass pill with 3 pulsing dots below the subtitle.
///
/// [slowHint] is shown under the loader once [slowHintAfter] has passed with
/// the splash still on screen (e.g. a cold Android Keystore read that takes
/// many seconds). It only informs: it never changes or cancels the restore.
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
  bool _visible = false;
  bool _showHint = false;
  Timer? _hintTimer;

  @override
  void initState() {
    super.initState();
    if (widget.slowHint != null) {
      _hintTimer = Timer(widget.slowHintAfter, () {
        if (mounted) setState(() => _showHint = true);
      });
    }
    _dotsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
  }

  // Reduce Motion: the dots hold still instead of looping.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncLoopWithReduceMotion(_dotsController, BBMotion.reduced(context));
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _dotsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;

    // Brand splash: violet stage, mascot, logo, three yellow dots.
    return Scaffold(
      backgroundColor: c.slab,
      body: Center(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: AnimatedOpacity(
              opacity: _visible ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 680),
              curve: Curves.easeOut,
              child: AnimatedScale(
                scale: _visible ? 1.0 : 0.94,
                duration: const Duration(milliseconds: 680),
                curve: Curves.easeOutCubic,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BBMascot(pose: BBMascotPose.wave, height: 260),
                    const SizedBox(height: 16),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(SKRadius.lg),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: BBLogo(height: 40),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Семейный отдых и яркие дни рождения',
                      textAlign: TextAlign.center,
                      style: SKTextStyles.body.copyWith(
                        color: c.onSlabMuted,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 28),
                    _GlassLoadingPill(controller: _dotsController),
                    if (_showHint && widget.slowHint != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        widget.slowHint!,
                        key: const ValueKey('splash-slow-hint'),
                        textAlign: TextAlign.center,
                        style: SKTextStyles.body.copyWith(
                          color: c.onSlabMuted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 84×36 pill loader — warm white tint, thin border, soft shadow, 3 coral dots.
/// No BackdropFilter: cream bg is solid, blur adds nothing.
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
