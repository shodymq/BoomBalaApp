// BoomBala 2.0 design tokens (Figma file o1e8H1ZFj2BZ8GccfP5BJ8, page 01 Foundations).
// Foundation only: nothing in the app reads these until MOBILE_REDESIGN_V2 screens
// are switched on. Use the semantic [BB2Colors] values in widgets, never raw hex.
// Dark mode values are NOT extracted yet (see docs/design/BOOMBALA_2_HANDOFF_AUDIT.md).

import 'package:flutter/painting.dart';

/// Primitive palette (Figma collection "Primitives").
abstract final class BB2Primitives {
  static const purple900 = Color(0xFF2A0C63);
  static const purple800 = Color(0xFF3A1380);
  static const purple700 = Color(0xFF481B94);
  static const purple600 = Color(0xFF5A1FC8);
  static const purple500 = Color(0xFF6A35C8);
  static const purple400 = Color(0xFF8A3CFF);
  static const purple100 = Color(0xFFF1EAFF);
  static const purple50 = Color(0xFFF4F2F8);

  static const yellow600 = Color(0xFFFFB300);
  static const yellow500 = Color(0xFFFFC21A);
  static const yellow400 = Color(0xFFFFE066);
  static const yellow100 = Color(0xFFFFF1BF);

  static const orange600 = Color(0xFFD9541A);
  static const orange500 = Color(0xFFFF7A1A);

  static const neutral0 = Color(0xFFFFFFFF);
  static const neutralBorder = Color(0xFFD9CCF5);
  static const neutralDivider = Color(0xFFECE6F6);
  static const neutralInk = Color(0xFF231048);
  static const neutralMuted = Color(0xFF6B6285);

  static const stateSuccess = Color(0xFF1F9D55);
  static const stateInfo = Color(0xFF2F6FEB);
  static const stateError = Color(0xFFC0392B);
}

/// Semantic colors (Figma collection "Semantic", mode Light).
class BB2Colors {
  const BB2Colors({
    required this.bgScreen,
    required this.bgCard,
    required this.bgChipActive,
    required this.bgHighlight,
    required this.textPrimary,
    required this.textSecondary,
    required this.textOnBrand,
    required this.textOnAccent,
    required this.textBrand,
    required this.brandPrimary,
    required this.brandPrimaryLight,
    required this.brandPrimaryDark,
    required this.brandAccent,
    required this.borderDefault,
    required this.borderDivider,
    required this.borderSelected,
    required this.stateSuccess,
    required this.stateInfo,
    required this.stateError,
  });

  final Color bgScreen;
  final Color bgCard;
  final Color bgChipActive;
  final Color bgHighlight;
  final Color textPrimary;
  final Color textSecondary;
  final Color textOnBrand;
  final Color textOnAccent;
  final Color textBrand;
  final Color brandPrimary;
  final Color brandPrimaryLight;
  final Color brandPrimaryDark;
  final Color brandAccent;
  final Color borderDefault;
  final Color borderDivider;
  final Color borderSelected;
  final Color stateSuccess;
  final Color stateInfo;
  final Color stateError;

  static const light = BB2Colors(
    bgScreen: BB2Primitives.purple50,
    bgCard: BB2Primitives.neutral0,
    bgChipActive: BB2Primitives.purple100,
    bgHighlight: BB2Primitives.yellow100,
    textPrimary: BB2Primitives.neutralInk,
    textSecondary: BB2Primitives.neutralMuted,
    textOnBrand: BB2Primitives.neutral0,
    textOnAccent: BB2Primitives.purple900,
    textBrand: BB2Primitives.purple700,
    brandPrimary: BB2Primitives.purple700,
    brandPrimaryLight: BB2Primitives.purple400,
    brandPrimaryDark: BB2Primitives.purple600,
    brandAccent: BB2Primitives.yellow500,
    borderDefault: BB2Primitives.neutralBorder,
    borderDivider: BB2Primitives.neutralDivider,
    borderSelected: BB2Primitives.purple400,
    stateSuccess: BB2Primitives.stateSuccess,
    stateInfo: BB2Primitives.stateInfo,
    stateError: BB2Primitives.stateError,
  );
}

/// Layout-independent shadows (Figma effect styles).
abstract final class BB2Shadows {
  static const card = [
    BoxShadow(color: Color(0x17481B94), offset: Offset(0, 6), blurRadius: 16, spreadRadius: -2),
  ];
  static const cardSelected = [
    BoxShadow(color: Color(0x40481B94), offset: Offset(0, 8), blurRadius: 20, spreadRadius: -4),
  ];
  static const header = [
    BoxShadow(color: Color(0x403A1380), offset: Offset(0, 6), blurRadius: 16, spreadRadius: -4),
  ];
  static const sheet = [
    BoxShadow(color: Color(0x24481B94), offset: Offset(0, -6), blurRadius: 22),
  ];
  static const screen = [
    BoxShadow(color: Color(0x242A1060), offset: Offset(0, 10), blurRadius: 28, spreadRadius: -4),
  ];
  static const buttonYellow = [
    BoxShadow(color: Color(0xFFB86A00), offset: Offset(0, 6)),
    BoxShadow(color: Color(0x59FFB300), offset: Offset(0, 16), blurRadius: 24, spreadRadius: -4),
  ];
  static const buttonPurple = [
    BoxShadow(color: Color(0xFF26085C), offset: Offset(0, 6)),
    BoxShadow(color: Color(0x66481B94), offset: Offset(0, 16), blurRadius: 24, spreadRadius: -4),
  ];
}

/// Text styles (Figma text styles). Rubik SemiBold for headings/buttons/prices,
/// Nunito for body. Family names are placeholders until the font decision
/// (audit section 8, item 1) and offline bundling land.
abstract final class BB2Text {
  static const _rubik = 'Rubik';
  static const _nunito = 'Nunito';

  static const headingXL = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 32, height: 38 / 32);
  static const headingL = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 28, height: 34 / 28);
  static const headingM = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 22, height: 28 / 22);
  static const headingS = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 18, height: 24 / 18);
  static const buttonL = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 18, height: 24 / 18);
  static const buttonM = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 16, height: 22 / 16);
  static const priceXL = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 32, height: 38 / 32);
  static const priceL = TextStyle(fontFamily: _rubik, fontWeight: FontWeight.w600, fontSize: 22, height: 28 / 22);
  static const bodyL = TextStyle(fontFamily: _nunito, fontWeight: FontWeight.w500, fontSize: 16, height: 24 / 16);
  static const bodyM = TextStyle(fontFamily: _nunito, fontWeight: FontWeight.w500, fontSize: 14, height: 20 / 14);
  static const bodyBold = TextStyle(fontFamily: _nunito, fontWeight: FontWeight.w700, fontSize: 14, height: 20 / 14);
  static const caption = TextStyle(fontFamily: _nunito, fontWeight: FontWeight.w600, fontSize: 12, height: 16 / 12);
  static const labelBold = TextStyle(fontFamily: _nunito, fontWeight: FontWeight.w700, fontSize: 13, height: 18 / 13);
  static const micro = TextStyle(fontFamily: _nunito, fontWeight: FontWeight.w700, fontSize: 10, height: 12 / 10);
}
