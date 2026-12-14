// lib/core/design_system/sk_design_tokens.dart
//
// Liquid Glass design tokens — spacing, radius, shadows, blur, motion, type.
// Use these in all new glass widgets. Existing StarKidsSpacing / StarKidsRadii
// / StarKidsShadows / SK remain unchanged for backward compatibility.

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// ── Typography ──────────────────────────────────────────────────────────────
//
// Brand pairing from boombala.kz: Nunito (display, nav, buttons, prices)
// + Onest (body). Both ship Cyrillic. Resolved through google_fonts, as the
// app already did; bundling the font files is a tracked follow-up.

abstract final class SKTypography {
  /// Registered google_fonts family names (e.g. `Nunito_900`), usable in raw
  /// `TextStyle(fontFamily: ...)`. Bundled Geist/Fraunces have no Cyrillic.
  static String get display =>
      GoogleFonts.nunito(fontWeight: FontWeight.w900).fontFamily!;
  static String get body => GoogleFonts.onest().fontFamily!;
  static String get mono => body;
  static List<String> get bodyFallback => [
        GoogleFonts.nunito(fontWeight: FontWeight.w400).fontFamily!,
      ];
}

/// Text style helpers — getters so Google Fonts can resolve lazily.
/// Colors are NOT baked in; always call [copyWith(color: c.textPrimary)].
abstract final class SKTextStyles {
  // Display — Nunito 900 (site H1/H2), tight tracking
  static TextStyle get d1 => GoogleFonts.nunito(
        fontSize: 40,
        fontWeight: FontWeight.w900,
        letterSpacing: -1.0,
        height: 1.04,
      );
  static TextStyle get d2 => GoogleFonts.nunito(
        fontSize: 32,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.8,
        height: 1.06,
      );
  static TextStyle get d3 => GoogleFonts.nunito(
        fontSize: 26,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.5,
        height: 1.1,
      );
  static TextStyle get h1 => GoogleFonts.nunito(
        fontSize: 22,
        fontWeight: FontWeight.w900,
        letterSpacing: -0.3,
        height: 1.15,
      );
  static TextStyle get h2 => GoogleFonts.nunito(
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.2,
        height: 1.2,
      );
  static TextStyle get h3 => GoogleFonts.nunito(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        height: 1.25,
      );

  /// Buttons, nav labels, badges, prices: Nunito 800.
  static TextStyle get button => GoogleFonts.nunito(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        height: 1.1,
      );
  static TextStyle get nav => GoogleFonts.nunito(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        height: 1.1,
      );

  /// Uppercase eyebrow, tracking .14em like the site hero label.
  static TextStyle get eyebrow => GoogleFonts.nunito(
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.8,
        height: 1.25,
      );
  static TextStyle get price => GoogleFonts.nunito(
        fontSize: 28,
        fontWeight: FontWeight.w900,
        height: 1.05,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Onest lacks the Kazakh-specific Cyrillic letters (Ә Ғ Қ Ң Ө Ұ Ү Һ І),
  /// so every body style falls back to Nunito Regular, which has them.
  static List<String> get bodyFallback => [
        GoogleFonts.nunito(fontWeight: FontWeight.w400).fontFamily!,
      ];

  // Body — Onest
  static TextStyle get bodyL => GoogleFonts.onest(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
      ).copyWith(fontFamilyFallback: bodyFallback);
  static TextStyle get body => GoogleFonts.onest(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
      ).copyWith(fontFamilyFallback: bodyFallback);
  static TextStyle get small => GoogleFonts.onest(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.4,
      ).copyWith(fontFamilyFallback: bodyFallback);
  static TextStyle get micro => GoogleFonts.onest(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ).copyWith(fontFamilyFallback: bodyFallback);

  static TextStyle get mono => GoogleFonts.onest(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.5,
        fontFeatures: const [FontFeature.tabularFigures()],
      ).copyWith(fontFamilyFallback: bodyFallback);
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
  static const tapTarget = 44.0; // a11y minimum
}

// ── Radius ──────────────────────────────────────────────────────────────────

abstract final class SKRadius {
  static const xs = 6.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0; // cards (site rounded-3xl)
  static const xl = 32.0; // hero cards, sheets (site rounded-[2rem])
  static const pill = 9999.0;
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
