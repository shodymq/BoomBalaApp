// Boom Bala brand primitives, ported from boombala.kz (components/ui/Decor.tsx,
// home/Hero.tsx, ui/SectionHeading.tsx, home/OpeningStatus.tsx).

import 'package:flutter/material.dart';

import '../sk_color_scheme.dart';
import '../sk_design_tokens.dart';
import '../sk_theme.dart';

/// Mascot poses shipped in `assets/brand/` and their hero-card placement.
///
/// One place describes every pose: the asset, its aspect ratio and how a hero
/// card should place it (height, bleed off the right/bottom edge, and how much
/// of the card width the text column may use so it never meets the figure).
/// See docs/redesign/BOOM_ASSET_BRIEF.md.
enum BBMascotPose {
  // Original five (1086x1448 canvases with side margins).
  wave(
    'wave',
    0.75,
    heroHeight: 236,
    heroRight: -18,
    heroBottom: -6,
    textFraction: 0.70,
  ),
  jump(
    'jump',
    0.75,
    heroHeight: 236,
    heroRight: -18,
    heroBottom: -6,
    textFraction: 0.66,
  ),
  present(
    'present',
    0.75,
    heroHeight: 250,
    heroRight: -14,
    heroBottom: -4,
    textFraction: 0.68,
  ),
  thumbs(
    'thumbs',
    0.75,
    heroHeight: 236,
    heroRight: -18,
    heroBottom: -6,
    textFraction: 0.70,
  ),
  wow(
    'wow',
    0.75,
    heroHeight: 236,
    heroRight: -18,
    heroBottom: -6,
    textFraction: 0.70,
  ),

  // Batch 1 (tight crops, transparent).
  ticketOffer(
    'boom_ticket_offer',
    0.70,
    heroHeight: 252,
    heroRight: 2,
    heroBottom: -14,
    textFraction: 0.56,
  ),
  emptyHands(
    'boom_empty_hands',
    0.546,
    heroHeight: 190,
    heroRight: 0,
    heroBottom: 0,
    textFraction: 1,
  ),
  giftBalloons(
    'boom_gift_balloons',
    0.644,
    heroHeight: 272,
    heroRight: -4,
    heroBottom: -8,
    textFraction: 0.60,
  ),
  celebrate(
    'boom_celebrate',
    0.80,
    heroHeight: 170,
    heroRight: 14,
    heroBottom: 12,
    textFraction: 0.60,
  ),
  megaphone(
    'boom_megaphone',
    0.795,
    heroHeight: 246,
    heroRight: -10,
    heroBottom: -10,
    textFraction: 0.62,
  ),
  beckonWalk(
    'boom_beckon_walk',
    0.57,
    heroHeight: 250,
    heroRight: 12,
    heroBottom: 0,
    textFraction: 1,
    mirrorInSlab: true,
  );

  const BBMascotPose(
    this.file,
    this.aspect, {
    required this.heroHeight,
    required this.heroRight,
    required this.heroBottom,
    required this.textFraction,
    this.mirrorInSlab = false,
  });

  final String file;

  /// Width / height of the image canvas.
  final double aspect;

  /// Default size and offsets inside a hero card.
  final double heroHeight;
  final double heroRight;
  final double heroBottom;

  /// Maximum fraction of the hero card width the text column may use.
  final double textFraction;

  /// Flip horizontally when used on the full-width slab (walking pose should
  /// lead into the content rather than off the screen).
  final bool mirrorInSlab;

  String get asset => 'assets/brand/$file.webp';
}

class BBMascot extends StatelessWidget {
  const BBMascot({
    super.key,
    this.pose = BBMascotPose.wave,
    this.height = 240,
    this.mirror = false,
  });

  final BBMascotPose pose;
  final double height;
  final bool mirror;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    Widget image = Image.asset(
      pose.asset,
      height: height,
      // Decode at display size (<= source) instead of the full 1100 px bitmap.
      cacheHeight: (height * dpr).round().clamp(64, 1100),
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => SizedBox(height: height),
    );
    if (mirror) {
      image = Transform.flip(flipX: true, child: image);
    }
    return ExcludeSemantics(child: image);
  }
}

class BBLogo extends StatelessWidget {
  const BBLogo({super.key, this.height = 36});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Boom Bala',
      image: true,
      child: Image.asset(
        'assets/brand/logo.webp',
        height: height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => Text(
          'Boom Bala',
          style: SKTextStyles.h2.copyWith(color: SKColors.grape700),
        ),
      ),
    );
  }
}

/// Wavy ground line from the site hero. Fills downward with [color].
class BBWave extends StatelessWidget {
  const BBWave({super.key, required this.color, this.height = 36});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _WavePainter(color)),
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 1440;
    final sy = size.height / 80;
    final p = Path()
      ..moveTo(0, 38 * sy)
      ..cubicTo(110 * sx, 6 * sy, 230 * sx, 2 * sy, 350 * sx, 30 * sy)
      ..cubicTo(470 * sx, 58 * sy, 590 * sx, 78 * sy, 720 * sx, 48 * sy)
      ..cubicTo(850 * sx, 18 * sy, 970 * sx, 2 * sy, 1090 * sx, 28 * sy)
      ..cubicTo(1210 * sx, 54 * sy, 1330 * sx, 72 * sy, 1440 * sx, 30 * sy)
      ..lineTo(1440 * sx, 80 * sy)
      ..lineTo(0, 80 * sy)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

/// Three-petal burst from the logo (used beside eyebrows).
class BBBurst extends StatelessWidget {
  const BBBurst({super.key, this.color, this.size = 24});

  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size * 1.15,
        height: size,
        child: CustomPaint(painter: _BurstPainter(color ?? SKColors.sun400)),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // viewBox -70 -100 140 110
    final k = size.width / 140;
    canvas.save();
    canvas.scale(k, size.height / 110);
    canvas.translate(70, 100);
    final petal = Path()
      ..moveTo(0, 0)
      ..cubicTo(-13, -26, -11, -58, 0, -84)
      ..cubicTo(11, -58, 13, -26, 0, 0)
      ..close();
    final fill = Paint()..color = color;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeJoin = StrokeJoin.round;
    void draw(double deg, double scale) {
      canvas.save();
      canvas.rotate(deg * 3.1415926535 / 180);
      canvas.scale(scale);
      canvas.drawPath(petal, fill);
      canvas.drawPath(petal, stroke);
      canvas.restore();
    }

    draw(-42, 0.82);
    draw(0, 1);
    draw(42, 0.82);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.color != color;
}

/// Hand-drawn yellow underline stroke under the highlighted hero word.
class BBUnderline extends StatelessWidget {
  const BBUnderline({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          bottom: -2,
          height: 12,
          child: CustomPaint(
            painter: _UnderlinePainter(color ?? SKColors.sun400),
          ),
        ),
      ],
    );
  }
}

class _UnderlinePainter extends CustomPainter {
  _UnderlinePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 200;
    final sy = size.height / 14;
    final path = Path()
      ..moveTo(3 * sx, 9 * sy)
      ..cubicTo(40 * sx, 2 * sy, 70 * sx, 12 * sy, 100 * sx, 7 * sy)
      ..cubicTo(130 * sx, 2 * sy, 165 * sx, 3 * sy, 197 * sx, 8 * sy);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_UnderlinePainter old) => old.color != color;
}

/// Violet stage behind the mascot: tone-on-tone giant "BOOM", mascot standing
/// on a yellow wave. Mobile adaptation of the site hero slab.
class BBHeroSlab extends StatelessWidget {
  const BBHeroSlab({
    super.key,
    this.height = 260,
    this.pose = BBMascotPose.wave,
    this.showWave = true,
    this.waveColor,
  });

  final double height;
  final BBMascotPose pose;
  final bool showWave;
  final Color? waveColor;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(child: ColoredBox(color: c.slab)),
          Positioned(
            left: -6,
            top: height * 0.02,
            child: ExcludeSemantics(
              child: Transform.rotate(
                angle: -0.105,
                child: Text(
                  'BOOM',
                  style: SKTextStyles.d1.copyWith(
                    fontSize: height * 0.56,
                    height: 1,
                    letterSpacing: -height * 0.03,
                    color: c.slabDeep,
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: showWave ? 4 : 0,
            child: BBMascot(
              pose: pose,
              height: height * 0.94,
              mirror: pose.mirrorInSlab,
            ),
          ),
          if (showWave)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: BBWave(color: waveColor ?? c.sun, height: 28),
            ),
        ],
      ),
    );
  }
}

/// Section header with the site's yellow bar eyebrow.
class BBSectionHeading extends StatelessWidget {
  const BBSectionHeading({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle,
  });

  final String eyebrow;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 3,
              decoration: BoxDecoration(
                color: c.sun,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                eyebrow.toUpperCase(),
                style: SKTextStyles.eyebrow.copyWith(color: SKColors.grape600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(title, style: SKTextStyles.d2.copyWith(color: SKColors.grape800)),
        if (subtitle != null) ...[
          const SizedBox(height: 12),
          Text(
            subtitle!,
            style: SKTextStyles.bodyL.copyWith(color: c.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// White pill with violet border and a status dot ("Boom Bala открыт").
class BBStatusPill extends StatelessWidget {
  const BBStatusPill({super.key, required this.label, this.open = true});

  final String label;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final dot = open ? c.success : SKColors.lava500;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(SKRadius.pill),
        border: Border.all(color: SKColors.grape700, width: 2),
        boxShadow: [BoxShadow(color: c.accentSoft, offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: SKTextStyles.button.copyWith(
                fontSize: 15,
                color: SKColors.grape800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Empty / error / info panel with the mascot. One look for every secondary
/// screen state (branches, notifications, menu, history ...).
class BBStatePanel extends StatelessWidget {
  const BBStatePanel({
    super.key,
    required this.title,
    required this.description,
    this.pose = BBMascotPose.wow,
    this.action,
    this.loading = false,
    this.icon,
  });

  final String title;
  final String description;
  final BBMascotPose pose;
  final Widget? action;
  final bool loading;

  /// Replaces the mascot (e.g. a lock for "sign in required").
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(SKRadius.xl),
              border: Border.all(color: c.hairline),
              boxShadow: SKShadows.soft,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading)
                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                else if (icon != null)
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: c.accent, size: 30),
                  )
                else
                  BBMascot(pose: pose, height: 120),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
                ),
                const SizedBox(height: 8),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: SKTextStyles.body.copyWith(color: c.textSecondary),
                ),
                if (action != null) ...[const SizedBox(height: 20), action!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
