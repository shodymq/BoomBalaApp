// lib/core/design_system/sk_design_tokens.dart
//
// Liquid Glass design tokens — spacing, radius, shadows, blur, motion, type.
// Use these in all new glass widgets. Existing StarKidsSpacing / StarKidsRadii
// / StarKidsShadows / SK remain unchanged for backward compatibility.

import 'package:flutter/material.dart';

// ── Typography ──────────────────────────────────────────────────────────────
//
// Play Hub Polish (design handoff 2026-12-10): Onest 400 / 500 / 700 for every
// style. Onest is bundled as a variable font (assets/fonts/, SIL OFL 1.1), so
// nothing is downloaded at runtime and google_fonts is no longer used.
// Onest lacks the Kazakh-specific Cyrillic letters (Ә Ғ Қ Ң Ө Ұ Ү Һ І), so
// every style falls back to bundled Nunito Regular, which has them.

abstract final class SKTypography {
  static const family = 'Onest';
  static const fallbackFamily = 'Nunito';

  /// Raw `fontFamily` for call sites that build a `TextStyle` by hand; set
  /// `fontWeight` (400 / 500 / 700) next to it.
  static const display = family;
  static const body = family;
  static const mono = family;
  static const bodyFallback = [fallbackFamily];
}

/// Text style helpers. Colors are NOT baked in; always call
/// `copyWith(color: c.textPrimary)`.
abstract final class SKTextStyles {
  static const _fb = SKTypography.bodyFallback;

  static TextStyle _t(
    double size,
    FontWeight weight, {
    double height = 1.3,
    double letterSpacing = 0,
    List<FontFeature>? features,
  }) =>
      TextStyle(
        fontFamily: SKTypography.family,
        fontFamilyFallback: _fb,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: letterSpacing,
        fontFeatures: features,
      );

  // Display / headings: Onest 700.
  static TextStyle get d1 =>
      _t(40, FontWeight.w700, height: 1.04, letterSpacing: -1.0);
  static TextStyle get d2 =>
      _t(32, FontWeight.w700, height: 1.06, letterSpacing: -0.8);
  static TextStyle get d3 =>
      _t(26, FontWeight.w700, height: 1.1, letterSpacing: -0.5);
  static TextStyle get h1 =>
      _t(22, FontWeight.w700, height: 1.15, letterSpacing: -0.3);
  static TextStyle get h2 =>
      _t(19, FontWeight.w700, height: 1.2, letterSpacing: -0.2);
  static TextStyle get h3 => _t(17, FontWeight.w700, height: 1.25);

  /// Buttons, nav labels, badges, prices: Onest 700 (labels 500 where quiet).
  static TextStyle get button => _t(17, FontWeight.w700, height: 1.1);
  static TextStyle get nav => _t(12, FontWeight.w500, height: 1.1);

  /// Uppercase eyebrow.
  static TextStyle get eyebrow =>
      _t(12, FontWeight.w700, height: 1.25, letterSpacing: 1.4);
  static TextStyle get price => _t(26, FontWeight.w700,
      height: 1.05, features: const [FontFeature.tabularFigures()]);

  // Body: Onest 400 / 500.
  static TextStyle get bodyL => _t(16, FontWeight.w400, height: 1.5);
  static TextStyle get body => _t(15, FontWeight.w400, height: 1.5);
  static TextStyle get small => _t(13, FontWeight.w400, height: 1.4);
  static TextStyle get micro =>
      _t(12, FontWeight.w500, height: 1.3, letterSpacing: 0.3);
  static TextStyle get mono => _t(12, FontWeight.w500,
      height: 1.3,
      letterSpacing: 0.4,
      features: const [FontFeature.tabularFigures()]);
}

// ── Spacing (4-pt scale) ────────────────────────────────────────────────────

abstract final class SKSpacing {
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x7 = 28.0;
  static const x8 = 32.0;
  static const x10 = 40.0;
  static const x12 = 48.0;
  static const gutter = 16.0;
  static const tapTarget = 48.0; // a11y minimum (Play Hub handoff)
}

// ── Radius ──────────────────────────────────────────────────────────────────

abstract final class SKRadius {
  static const xs = 6.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0; // cards (site rounded-3xl)
  static const xl = 32.0; // hero cards, sheets (site rounded-[2rem])
  static const pill = 9999.0;

  // Play Hub Polish handoff radii.
  static const control = 13.0;
  static const button = 15.0;
  static const card = 22.0;
  static const nav = 26.0;
}

// ── Shadows / elevation ─────────────────────────────────────────────────────

abstract final class SKShadows {
  /// Site `--shadow-soft`: 0 10px 30px -16px rgb(41 13 92 / .18).
  static const soft = [
    BoxShadow(
      color: Color(0x2E290D5C),
      blurRadius: 30,
      spreadRadius: -16,
      offset: Offset(0, 10),
    ),
  ];
  static const sm = [
    BoxShadow(color: Color(0x14290D5C), blurRadius: 2, offset: Offset(0, 1)),
  ];
  static const md = soft;
  static const lg = [
    BoxShadow(
      color: Color(0x33290D5C),
      blurRadius: 40,
      spreadRadius: -12,
      offset: Offset(0, 18),
    ),
  ];
  static const pill = soft;

  /// Hard bottom edges used by the site's pill buttons (press collapses them).
  static const ctaYellowEdge = [
    BoxShadow(color: Color(0xFFB98600), offset: Offset(0, 4)),
  ];
  static const ctaVioletEdge = [
    BoxShadow(color: Color(0xFF290D5C), offset: Offset(0, 4)),
  ];
  static const ctaBlue = ctaVioletEdge;
}

// ── Blur (direct sigma values, capped at 14 for Android performance) ────────

abstract final class SKBlur {
  static const subtle = 8.0; // app bar strip
  static const base = 13.0; // default glass (bottom nav)
  static const heavy = 14.0; // drawer (open infrequently)
  static const max = 14.0; // absolute ceiling — Android sigma cap

  // Pass directly as ImageFilter.blur(sigmaX: value, sigmaY: value).
}

// ── Opacity tokens ──────────────────────────────────────────────────────────

abstract final class SKOpacity {
  static const glassPanel = 0.62;
  static const glassPill = 0.55;
  static const glassDrawer = 0.85;
  static const glassSheet = 1.00; // sheet body is solid; chrome is glass
  static const scrim = 0.42;
}

// ── Motion ──────────────────────────────────────────────────────────────────

abstract final class SKMotion {
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 320);
  // ≈ CSS cubic-bezier(0.2, 0.8, 0.2, 1) — snappy deceleration.
  static const curve = Cubic(0.2, 0.8, 0.2, 1.0);
}
