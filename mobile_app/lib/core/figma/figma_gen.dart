// Runtime helpers for pages generated from Figma by tool/figma_gen/gen.py.
// Generated pages place every layer at its Figma coordinates, so they match
// the frame 1:1 on a 390 pt wide screen.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  // Auto-width boxes get 24 pt of slack so the text never wraps; shift the box
  // so centred and right-aligned text stays on the Figma centre / edge.
  final shift = !nowrap
      ? 0.0
      : align == TextAlign.center
          ? 12.0
          : align == TextAlign.right
              ? 24.0
              : 0.0;
  return Positioned(
    left: l - shift,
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
              // On windows smaller than 390 x 844 (a desktop browser) the canvas
              // shrinks to fit instead of cutting off the bottom buttons.
              : LayoutBuilder(builder: (context, c) {
                  // Phones taller than 844 pt (iPhone 15 and newer) scale the
                  // canvas up slightly so sheets reach the bottom edge.
                  final k = math
                      .min(c.maxWidth / 390, c.maxHeight / height)
                      .clamp(0.0, 1.15);
                  return Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: 390 * k,
                      height: height * k,
                      child: FittedBox(fit: BoxFit.fill, child: canvas),
                    ),
                  );
                }),
        ),
      ),
    );
  }
}

/// Set to false in tests so looping animations do not block pumpAndSettle.
bool gGenAnimations = true;

class GenTile {
  const GenTile(this.x, this.y, this.w, this.h, this.asset);

  final double x, y, w, h;
  final String asset;
}

/// Onboarding photo mosaic (Figma 24:10 -> 86:217): outer columns drift up 36
/// while the middle one drifts down, ping-pong every 2.6 s with ease in/out.
Widget gMosaic(BuildContext context,
        {required double l,
        required double t,
        required double w,
        required double h,
        required double radius,
        required List<GenTile> tiles}) =>
    Positioned(
      left: l,
      top: t,
      width: w,
      height: h,
      child: ClipRect(child: _GenMosaic(tiles: tiles, radius: radius)),
    );

class _GenMosaic extends StatefulWidget {
  const _GenMosaic({required this.tiles, required this.radius});

  final List<GenTile> tiles;
  final double radius;

  @override
  State<_GenMosaic> createState() => _GenMosaicState();
}

class _GenMosaicState extends State<_GenMosaic>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600));

  @override
  void initState() {
    super.initState();
    if (gGenAnimations) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: CurvedAnimation(parent: _c, curve: Curves.easeInOut),
        builder: (context, _) {
          final v = Curves.easeInOut.transform(_c.value);
          return Stack(clipBehavior: Clip.none, children: [
            for (final tile in widget.tiles)
              Positioned(
                left: tile.x,
                top: tile.y + (tile.x > 100 && tile.x < 200 ? 36 : -36) * v,
                width: tile.w,
                height: tile.h,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.radius),
                    image: DecorationImage(
                        image: AssetImage(tile.asset), fit: BoxFit.cover),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x591a0650),
                          offset: Offset(0, 6),
                          blurRadius: 14,
                          spreadRadius: -2),
                    ],
                  ),
                ),
              ),
          ]);
        },
      );
}

/// A text input drawn in the Figma value style, for `Input / …` slots.
class GenTextInput extends StatelessWidget {
  const GenTextInput({
    super.key,
    this.controller,
    this.hint = '',
    this.keyboardType,
    this.formatters = const [],
    this.onChanged,
    this.size = 16,
  });

  final TextEditingController? controller;
  final String hint;
  final TextInputType? keyboardType;
  final List<TextInputFormatter> formatters;
  final ValueChanged<String>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    TextStyle style(Color c) => TextStyle(
        inherit: false,
        textBaseline: TextBaseline.alphabetic,
        fontFamily: 'AuthNunitoVariable',
        fontSize: size,
        fontVariations: const [FontVariation('wght', 500)],
        color: c);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: formatters,
        onChanged: onChanged,
        style: style(figmaColor(context, figmaInk)),
        cursorColor: const Color(0xff8a3cff),
        decoration: InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: hint,
          hintStyle: style(figmaColor(context, figmaMuted)),
        ),
      ),
    );
  }
}

/// Six-digit code entry laid over the Figma digit boxes (52 wide, 6 apart).
class GenCodeField extends StatefulWidget {
  const GenCodeField({super.key, this.length = 6, this.onChanged, this.onDone});

  final int length;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onDone;

  @override
  State<GenCodeField> createState() => _GenCodeFieldState();
}

class _GenCodeFieldState extends State<GenCodeField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _controller.text;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _focus.requestFocus,
      child: Stack(children: [
        for (var i = 0; i < widget.length; i++)
          Positioned(
            left: i * 58.0,
            top: 0,
            width: 52,
            height: 58,
            child: Center(
              child: Text(i < text.length ? text[i] : '',
                  style: TextStyle(
                      inherit: false,
                      fontFamily: 'AuthRubik',
                      fontSize: 22,
                      fontVariations: const [FontVariation('wght', 500)],
                      color: figmaColor(context, figmaInk))),
            ),
          ),
        Opacity(
          opacity: 0,
          child: TextField(
            controller: _controller,
            focusNode: _focus,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: widget.length,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(counterText: ''),
            onChanged: (v) {
              setState(() {});
              widget.onChanged?.call(v);
              if (v.length == widget.length) widget.onDone?.call(v);
            },
          ),
        ),
      ]),
    );
  }
}

/// Language radio card of the Figma language / theme sheet (`Radio / …` layers),
/// drawn in its selected or unselected state.
class GenRadioChoice extends StatelessWidget {
  const GenRadioChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 342,
            height: 50,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: gc(context, 0xFFF4F2F8, 0xFF120E24),
              border: selected
                  ? Border.all(
                      color: gc(context, 0xFF8A3CFF, 0xFFA77BFF), width: 2)
                  : null,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Stack(clipBehavior: Clip.none, children: [
              gText(context,
                  l: selected ? 18 : 18,
                  t: 13,
                  w: 250,
                  h: 20,
                  ru: label,
                  family: 'Nunito',
                  weight: 700,
                  size: 14,
                  lh: 20,
                  color: gc(context, 0xFF231048, 0xFFF3EEFF),
                  single: true),
              Positioned(
                left: 302,
                top: 14,
                width: 22,
                height: 22,
                child: DecoratedBox(
                  decoration: selected
                      ? const BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF8A3CFF), Color(0xFF5A1FC8)]),
                          shape: BoxShape.circle)
                      : BoxDecoration(
                          border: Border.all(
                              color: gc(context, 0xFFD9CCF5, 0xFF3A2F66),
                              width: 2),
                          shape: BoxShape.circle),
                ),
              ),
            ]),
          ),
        ),
      );
}

/// Theme chip of the Figma language / theme sheet (`Theme / …` layers).
class GenThemeChip extends StatelessWidget {
  const GenThemeChip({
    super.key,
    required this.label,
    required this.width,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final double width;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: width,
            height: 44,
            decoration: BoxDecoration(
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF8A3CFF), Color(0xFF5A1FC8)])
                  : null,
              color: selected ? null : gc(context, 0xFFF4F2F8, 0xFF120E24),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Stack(clipBehavior: Clip.none, children: [
              gText(context,
                  l: 0,
                  t: 12,
                  w: width,
                  h: 18,
                  ru: label,
                  family: 'Nunito',
                  weight: 700,
                  size: 13,
                  lh: 18,
                  color: selected
                      ? const Color(0xFFFFFFFF)
                      : gc(context, 0xFF231048, 0xFFF3EEFF),
                  align: TextAlign.center,
                  single: true),
            ]),
          ),
        ),
      );
}
