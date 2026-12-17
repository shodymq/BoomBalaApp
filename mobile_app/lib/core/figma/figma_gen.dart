// Runtime helpers for pages generated from Figma by tool/figma_gen/gen.py.
// Generated pages place every layer at its Figma coordinates, so they match
// the frame 1:1 on a 390 pt wide screen.
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../l10n/app_l10n.dart';
import 'figma_screen.dart';

/// Light/dark colour pair. Colours are ARGB ints.
Color gc(BuildContext context, int light, [int? dark]) =>
    figmaIsDark(context) && dark != null ? Color(dark) : Color(light);

VoidCallback? gTap(Map<String, VoidCallback> taps, String name, int nth) =>
    taps['$name#$nth'] ??
    (nth == 1 || taps.containsKey(name) ? taps[name] : null);

/// A positioned layer: optional decoration, clipping, opacity and tap.
Widget gBox(
  BuildContext context, {
  required double l,
  required double t,
  required double w,
  required double h,
  BoxDecoration? deco,
  bool clip = false,
  double opacity = 1,
  VoidCallback? tap,
  List<Widget> children = const [],
}) {
  Widget child = SizedBox(
    width: w,
    height: h,
    child: Stack(clipBehavior: Clip.none, children: children),
  );
  if (deco != null) {
    child = Container(
      width: w,
      height: h,
      decoration: deco,
      clipBehavior: clip ? Clip.antiAlias : Clip.none,
      child: Stack(clipBehavior: Clip.none, children: children),
    );
  } else if (clip) {
    child = ClipRect(
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(clipBehavior: Clip.none, children: children),
      ),
    );
  }
  if (opacity != 1) child = Opacity(opacity: opacity, child: child);
  if (tap != null) {
    child = Semantics(
      button: true,
      child: GestureDetector(
          behavior: HitTestBehavior.opaque, onTap: tap, child: child),
    );
  }
  return Positioned(left: l, top: t, width: w, height: h, child: child);
}

/// A text layer. [kk] falls back to [ru] when no Kazakh string exists.
Widget gText(
  BuildContext context, {
  required double l,
  required double t,
  required double w,
  required double h,
  required String ru,
  String? kk,
  required String family,
  required double weight,
  required double size,
  required double lh,
  double ls = 0,
  required Color color,
  TextAlign align = TextAlign.left,
  bool nowrap = false,
  VoidCallback? tap,
  double opacity = 1,
  Map<String, Color> accents = const {},
  bool single = false,
}) {
  final text = AppL10n.of(context).t(ru, kk ?? ru);
  final style = TextStyle(
    inherit: false,
    fontFamily: family == 'Rubik' ? 'AuthRubik' : 'AuthNunitoVariable',
    fontSize: size,
    height: lh == 0 ? null : lh / size,
    letterSpacing: ls,
    fontWeight: FontWeight.w400,
    fontVariations: [FontVariation('wght', weight)],
    color: color,
    textBaseline: TextBaseline.alphabetic,
  );
  final spans = _accentSpans(text, accents);
  Widget child = spans == null
      ? Text(text,
          textAlign: align,
          softWrap: !nowrap,
          maxLines: nowrap ? 1 : null,
          overflow: TextOverflow.visible,
          style: style)
      : Text.rich(TextSpan(children: spans),
          textAlign: align,
          softWrap: !nowrap,
          maxLines: nowrap ? 1 : null,
          overflow: TextOverflow.visible,
          style: style);
  if (single && !nowrap) {
    // One-line labels shrink to the Figma box instead of wrapping, so longer
    // Kazakh strings keep the layout.
    child = SizedBox(
      width: w,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: align == TextAlign.center
            ? Alignment.center
            : align == TextAlign.right
                ? Alignment.centerRight
                : Alignment.centerLeft,
        child: Text(text, softWrap: false, maxLines: 1, style: style),
      ),
    );
  }
  if (opacity != 1) child = Opacity(opacity: opacity, child: child);
  if (tap != null) {
    child = Semantics(
      button: true,
      child: GestureDetector(
          behavior: HitTestBehavior.opaque, onTap: tap, child: child),
    );
  }
  return Positioned(
    left: l,
    top: t,
    width: nowrap ? w + 24 : w,
    child: nowrap && align != TextAlign.left
        ? Align(
            alignment: align == TextAlign.center
                ? Alignment.center
                : Alignment.centerRight,
            child: child)
        : child,
  );
}

List<InlineSpan>? _accentSpans(String text, Map<String, Color> accents) {
  if (accents.isEmpty) return null;
  final spans = <InlineSpan>[];
  var rest = text;
  var found = false;
  while (rest.isNotEmpty) {
    int best = -1;
    String? key;
    for (final k in accents.keys) {
      final at = rest.indexOf(k);
      if (at >= 0 && (best < 0 || at < best)) {
        best = at;
        key = k;
      }
    }
    if (key == null) {
      spans.add(TextSpan(text: rest));
      break;
    }
    found = true;
    if (best > 0) spans.add(TextSpan(text: rest.substring(0, best)));
    spans.add(TextSpan(text: key, style: TextStyle(color: accents[key])));
    rest = rest.substring(best + key.length);
  }
  return found ? spans : null;
}

Widget gSvg(BuildContext context,
        {required double l,
        required double t,
        required double w,
        required double h,
        required String asset,
        VoidCallback? tap,
        double opacity = 1}) =>
    gBox(context,
        l: l,
        t: t,
        w: w,
        h: h,
        tap: tap,
        opacity: opacity,
        children: [
          Positioned.fill(
              child: SvgPicture.asset(asset,
                  width: w, height: h, excludeFromSemantics: true)),
        ]);

/// A whole generated screen: background, 390 × [height] canvas and layers.
class GenScreen extends StatelessWidget {
  const GenScreen({
    super.key,
    required this.background,
    required this.height,
    required this.children,
    this.bottom,
    this.scroll = false,
  });

  final BoxDecoration background;
  final double height;
  final List<Widget> children;
  final Widget? bottom;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final canvas = SizedBox(
      width: 390,
      height: height,
      child: Stack(clipBehavior: Clip.none, children: children),
    );
    return Scaffold(
      bottomNavigationBar: bottom,
      body: DecoratedBox(
        decoration: background,
        child: SizedBox.expand(
          child: scroll
              ? SingleChildScrollView(child: Center(child: canvas))
              : Align(alignment: Alignment.topCenter, child: canvas),
        ),
      ),
    );
  }
}
