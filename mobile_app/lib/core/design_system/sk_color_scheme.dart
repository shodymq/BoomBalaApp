// lib/core/design_system/sk_color_scheme.dart
//
// Boom Bala colour tokens. Source of truth: boombala.kz globals.css @theme
// (PR #68 head 5d85e36). Violet brand scale + sun yellow accent + lava orange.

import 'package:flutter/material.dart';

/// Raw palette, mirrors the website `@theme` block one to one.
abstract final class SKColors {
  static const brandTop = Color(0xFF8A3CFF);
  static const brandBottom = Color(0xFF5A1FC8);
  static const brandDeep = Color(0xFF2B0D66);

  // Paper / ink
  static const paper = Color(0xFFF4F2F8);
  static const ink = Color(0xFF231048);
  static const muted = Color(0xFF625575);
  static const line = Color(0xFFE0D8EE);

  // Grape (brand violet)
  static const grape50 = Color(0xFFF5F0FF);
  static const grape100 = Color(0xFFECE3FF);
  static const grape200 = Color(0xFFD8C7FF);
  static const grape500 = Color(0xFF8A3CFF);
  static const grape600 = Color(0xFF5A1FC8);
  static const grape700 = Color(0xFF481B94);
  static const grape800 = Color(0xFF3B1485);
  static const grape900 = Color(0xFF290D5C);

  // Sun (accent / CTA)
  static const sun100 = Color(0xFFFFF3C2);
  static const sun300 = Color(0xFFFFE066);
  static const sun400 = Color(0xFFFFC21A);
  static const sun500 = Color(0xFFF2B200);

  /// Hard bottom edge of the yellow button on the site (`#b98600`).
  static const sunEdge = Color(0xFFB86A00);

  // Lava (discount badge only)
  static const lava500 = Color(0xFFFF7A1A);

  // Semantic
  static const mint500 = Color(0xFF0EA572);
  static const mint100 = Color(0xFFD7F0E5);
  static const amber500 = Color(0xFFF59E0B);
  static const amber100 = Color(0xFFFFEFCB);
  static const danger500 = Color(0xFFDC2626);
  static const danger100 = Color(0xFFFFE1DC);
}

/// Resolved color tokens for the active theme.
/// Access via [SKTheme.of(context).colors] — never instantiate directly.
class SKColorScheme {
  final Color bg;
  final Color elevated;
  final Color raised;
  final Color inverse;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color textDisabled;

  final Color accent;
  final Color accentSoft;

  final Color cta;
  final Color ctaPressed;
  final Color ctaSoft;

  /// Yellow accent: header CTA, highlights, underline strokes.
  final Color sun;
  final Color sunSoft;
  final Color onSun;
  final Color sunEdge;

  /// Violet slab used behind the mascot / dark cards.
  final Color slab;
  final Color slabDeep;
  final Color onSlab;
  final Color onSlabMuted;

  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;

  final Color divider;
  final Color hairline;

  // Legacy glass tints. The site has no glass, so these resolve to near-solid
  // paper/white and stay only for widgets that still reference them.
  final Color glassTint;
  final Color glassTint2;
  final Color glassBorder;
  final Color glassShine;

  const SKColorScheme._({
    required this.bg,
    required this.elevated,
    required this.raised,
    required this.inverse,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.textDisabled,
    required this.accent,
    required this.accentSoft,
    required this.cta,
    required this.ctaPressed,
    required this.ctaSoft,
    required this.sun,
    required this.sunSoft,
    required this.onSun,
    required this.sunEdge,
    required this.slab,
    required this.slabDeep,
    required this.onSlab,
    required this.onSlabMuted,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.divider,
    required this.hairline,
    required this.glassTint,
    required this.glassTint2,
    required this.glassBorder,
    required this.glassShine,
  });

  factory SKColorScheme.light() => const SKColorScheme._(
        bg: SKColors.paper,
        elevated: Colors.white,
        raised: Colors.white,
        inverse: SKColors.grape900,
        textPrimary: SKColors.ink,
        textSecondary: SKColors.muted,
        textTertiary: Color(0x991D1236), // ink 60%
        textDisabled: Color(0x591D1236), // ink 35%
        accent: SKColors.grape700,
        accentSoft: SKColors.grape100,
        cta: SKColors.grape700,
        ctaPressed: SKColors.grape800,
        ctaSoft: SKColors.grape100,
        sun: SKColors.sun400,
        sunSoft: SKColors.sun100,
        onSun: SKColors.grape900,
        sunEdge: SKColors.sunEdge,
        slab: SKColors.grape700,
        slabDeep: SKColors.grape800,
        onSlab: Colors.white,
        onSlabMuted: SKColors.grape200,
        success: SKColors.mint500,
        successSoft: SKColors.mint100,
        warning: SKColors.amber500,
        warningSoft: SKColors.amber100,
        danger: SKColors.danger500,
        dangerSoft: SKColors.danger100,
        divider: SKColors.line,
        hairline: SKColors.line,
        glassTint: Color(0xF5FBF9FF),
        glassTint2: Color(0xEBFFFFFF),
        glassBorder: SKColors.line,
        glassShine: Color(0x00FFFFFF),
      );

  /// Dark variant is derived from grape-900 (the site ships light only).
  factory SKColorScheme.dark() => const SKColorScheme._(
        bg: Color(0xFF160A33),
        elevated: Color(0xFF211045),
        raised: Color(0xFF2B1859),
        inverse: SKColors.paper,
        textPrimary: Color(0xFFF5F0FF),
        textSecondary: Color(0xFFC9BCE8),
        textTertiary: Color(0xFF9A8BC0),
        textDisabled: Color(0x66F5F0FF),
        accent: SKColors.grape200,
        accentSoft: Color(0x337A3FE0),
        cta: SKColors.grape500,
        ctaPressed: SKColors.grape600,
        ctaSoft: Color(0x337A3FE0),
        sun: SKColors.sun400,
        sunSoft: Color(0x33FFC60A),
        onSun: SKColors.grape900,
        sunEdge: SKColors.sunEdge,
        slab: SKColors.grape700,
        slabDeep: SKColors.grape800,
        onSlab: Colors.white,
        onSlabMuted: SKColors.grape200,
        success: SKColors.mint500,
        successSoft: Color(0x2E0EA572),
        warning: SKColors.amber500,
        warningSoft: Color(0x2EF59E0B),
        danger: Color(0xFFEF4444),
        dangerSoft: Color(0x2EDC2626),
        divider: Color(0x1FD8C7FF),
        hairline: Color(0x29D8C7FF),
        glassTint: Color(0xF5211045),
        glassTint2: Color(0xEB2B1859),
        glassBorder: Color(0x29D8C7FF),
        glassShine: Color(0x00FFFFFF),
      );
}
