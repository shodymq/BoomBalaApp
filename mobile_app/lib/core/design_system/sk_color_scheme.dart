// lib/core/design_system/sk_color_scheme.dart
//
// Boom Bala colour tokens. Source of truth: boombala.kz globals.css @theme
// (PR #68 head 5d85e36). Violet brand scale + sun yellow accent + lava orange.

import 'package:flutter/material.dart';

/// Raw palette, mirrors the website `@theme` block one to one.
abstract final class SKColors {
  // Paper / ink
  static const paper = Color(0xFFFBF9FF);
  static const ink = Color(0xFF1D1236);
  static const muted = Color(0xFF5C5075);
  static const line = Color(0xFFE7DFF7);

  // Grape (brand violet)
  static const grape50 = Color(0xFFF5F0FF);
  static const grape100 = Color(0xFFECE3FF);
  static const grape200 = Color(0xFFD8C7FF);
  static const grape500 = Color(0xFF7A3FE0);
  static const grape600 = Color(0xFF6428C9);
  static const grape700 = Color(0xFF4D1BA3);
  static const grape800 = Color(0xFF3B1485);
  static const grape900 = Color(0xFF290D5C);

  // Sun (accent / CTA)
  static const sun100 = Color(0xFFFFF3C2);
  static const sun300 = Color(0xFFFFD84A);
  static const sun400 = Color(0xFFFFC60A);
  static const sun500 = Color(0xFFF2B200);

  /// Hard bottom edge of the yellow button on the site (`#b98600`).
  static const sunEdge = Color(0xFFB98600);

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

  // Play Hub handoff additions.
  final Color field;
  final Color skeleton;
  final Color skeletonHighlight;
  final Color inactive;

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
    required this.field,
    required this.skeleton,
    required this.skeletonHighlight,
    required this.inactive,
  });

  /// Play Hub Polish (flutter_tokens.json, design handoff 2026-12-10).
  factory SKColorScheme.light() => const SKColorScheme._(
        bg: Color(0xFFF8F5FC),
        elevated: Color(0xFFFFFFFF),
        raised: Color(0xFFFFFFFF),
        inverse: Color(0xFF20162B),
        textPrimary: Color(0xFF23143B),
        textSecondary: Color(0xFF706781),
        textTertiary: Color(0xFF756D83), // tokens.inactive
        textDisabled: Color(0x6623143B),
        accent: Color(0xFF481B94),
        accentSoft: Color(0xFFF0E9FA),
        cta: Color(0xFF481B94),
        ctaPressed: Color(0xFF3B1485),
        ctaSoft: Color(0xFFF0E9FA),
        sun: Color(0xFFFFD025),
        sunSoft: Color(0xFFFFF2C7),
        onSun: Color(0xFF23143B),
        sunEdge: SKColors.sunEdge,
        slab: Color(0xFF481B94),
        slabDeep: Color(0xFF3B1485),
        onSlab: Color(0xFFFFFFFF),
        onSlabMuted: SKColors.grape200,
        success: Color(0xFF16784F),
        successSoft: Color(0xFFDDF5E8),
        warning: SKColors.amber500,
        warningSoft: SKColors.amber100,
        danger: Color(0xFFB42345),
        dangerSoft: Color(0xFFFCE9EF),
        divider: Color(0xFFE4DDEC),
        hairline: Color(0xFFE4DDEC),
        glassTint: Color(0xF5F8F5FC),
        glassTint2: Color(0xEBFFFFFF),
        glassBorder: Color(0xFFE4DDEC),
        glassShine: Color(0x00FFFFFF),
        field: Color(0xFFF7F5FA),
        skeleton: Color(0xFFE7DFF1),
        skeletonHighlight: Color(0xFFF1EBF7),
        inactive: Color(0xFF756D83),
      );

  factory SKColorScheme.dark() => const SKColorScheme._(
        bg: Color(0xFF171022),
        elevated: Color(0xFF241A35),
        raised: Color(0xFF33234A),
        inverse: Color(0xFFF6F0FF),
        textPrimary: Color(0xFFF6F0FF),
        textSecondary: Color(0xFFC1B4D3),
        textTertiary: Color(0xFFB5A7C9), // tokens.inactive
        textDisabled: Color(0x66F6F0FF),
        accent: Color(0xFFC8A6FF),
        accentSoft: Color(0xFF33234A),
        cta: Color(0xFF481B94),
        ctaPressed: Color(0xFF3B1485),
        ctaSoft: Color(0xFF33234A),
        sun: Color(0xFFFFD025),
        sunSoft: Color(0xFF3D3022),
        onSun: Color(0xFF23143B),
        sunEdge: SKColors.sunEdge,
        slab: Color(0xFF481B94),
        slabDeep: Color(0xFF3B1485),
        onSlab: Color(0xFFFFFFFF),
        onSlabMuted: SKColors.grape200,
        success: Color(0xFF9CE7C1),
        successSoft: Color(0xFF1F3C35),
        warning: SKColors.amber500,
        warningSoft: Color(0x2EF59E0B),
        danger: Color(0xFFFFB0C1),
        dangerSoft: Color(0xFF472437),
        divider: Color(0xFF49375F),
        hairline: Color(0xFF49375F),
        glassTint: Color(0xF5241A35),
        glassTint2: Color(0xEB33234A),
        glassBorder: Color(0xFF49375F),
        glassShine: Color(0x00FFFFFF),
        field: Color(0xFF2B203D),
        skeleton: Color(0xFF392C4C),
        skeletonHighlight: Color(0xFF2E233F),
        inactive: Color(0xFFB5A7C9),
      );
}
