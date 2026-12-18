import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../l10n/app_l10n.dart';

const figmaBackground = Color(0xfff4f2f8);
const figmaInk = Color(0xff231048);
const figmaPurple = Color(0xff3a1380);
const figmaMuted = Color(0xff6b6285);
const figmaDarkBackground = Color(0xff120e24);
const figmaDarkSurface = Color(0xff221a44);
const figmaDarkHeading = Color(0xfff1eaff);

bool figmaIsDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

Color figmaSurface(BuildContext context) =>
    figmaIsDark(context) ? figmaDarkSurface : Colors.white;

Color figmaColor(BuildContext context, Color color) {
  if (!figmaIsDark(context)) return color;
  if (color == figmaInk) return figmaDarkHeading;
  if (color == figmaMuted) return const Color(0xffb8abd4);
  return color;
}

TextStyle figmaText(double size, double height, Color color,
        {double weight = 600, bool nunito = false}) =>
    TextStyle(
      inherit: false,
      fontFamily: nunito ? 'AuthNunitoVariable' : 'AuthRubik',
      fontSize: size,
      textBaseline: TextBaseline.alphabetic,
      height: height / size,
      fontWeight: FontWeight.w400,
      fontVariations: [FontVariation('wght', weight)],
      color: color,
      letterSpacing: 0,
    );

class FigmaScreen extends StatelessWidget {
  const FigmaScreen({
    super.key,
    required this.title,
    required this.body,
    this.backgroundColor,
    this.onBack,
    this.footer,
    this.headerBottom,
    this.boldBack = false,
    this.titleTop,
  });

  /// Figma frames built with the text chevron use a heavier, taller glyph.
  final bool boldBack;

  /// Top of the title text for frames whose title is not at the default y.
  final double? titleTop;
  final String title;
  final Widget body;
  final Color? backgroundColor;
  final VoidCallback? onBack;
  final Widget? footer;
  final Widget? headerBottom;

  @override
  Widget build(BuildContext context) {
    final top = math.max(0.0, MediaQuery.paddingOf(context).top - 44);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: backgroundColor ??
            (figmaIsDark(context) ? figmaDarkBackground : figmaBackground),
        body: Column(
          children: [
            Stack(
              children: [
                Column(children: [
                  AnnotatedRegion<SystemUiOverlayStyle>(
                    value: SystemUiOverlayStyle.light,
                    child: Container(
                      height: 118 + top,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                        ),
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(32),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x403a1380),
                            offset: Offset(0, 6),
                            blurRadius: 16,
                            spreadRadius: -4,
                          ),
                        ],
                      ),
                      child: Stack(
                        children: [
                          if (onBack != null)
                            Positioned(
                              top: (boldBack ? 44 : 49) + top,
                              left: boldBack ? 8 : 12,
                              child: Semantics(
                                button: true,
                                label: 'Назад',
                                child: GestureDetector(
                                  onTap: onBack,
                                  child: SizedBox(
                                    width: 40,
                                    height: 44,
                                    child: Center(
                                      child: SvgPicture.asset(
                                          boldBack
                                              ? 'assets/images/figma_back_bold.svg'
                                              : 'assets/images/figma_back.svg',
                                          width: 24,
                                          height: 24,
                                          excludeFromSemantics: true),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned(
                            top: (titleTop ?? (boldBack ? 56 : 57)) + top,
                            left: onBack == null ? 24 : 56,
                            right: 16,
                            child: Text(title,
                                style: figmaText(onBack == null ? 28 : 22,
                                    onBack == null ? 34 : 28, Colors.white)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (headerBottom != null) const SizedBox(height: 30),
                ]),
                if (headerBottom != null)
                  Positioned(
                    top: 108 + top,
                    left: 24,
                    right: 24,
                    child: headerBottom!,
                  ),
              ],
            ),
            Expanded(child: body),
          ],
        ),
        bottomNavigationBar: footer,
      ),
    );
  }
}

class FigmaFooter extends StatelessWidget {
  const FigmaFooter(
      {super.key,
      required this.label,
      required this.onPressed,
      this.purple = false,
      this.floating = false,
      this.bottomPadding});

  final String label;
  final VoidCallback? onPressed;
  final bool purple;
  final bool floating;
  final double? bottomPadding;

  @override
  Widget build(BuildContext context) {
    final bottom = bottomPadding ??
        math.max(
            floating ? 44.0 : 36.0, MediaQuery.paddingOf(context).bottom + 2);
    return Container(
      padding: EdgeInsets.fromLTRB(24, floating ? 0 : 18, 24, bottom),
      decoration: floating
          ? null
          : BoxDecoration(
              color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x24481b94),
                  offset: Offset(0, -6),
                  blurRadius: 22,
                ),
              ],
            ),
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        child: GestureDetector(
          onTap: onPressed,
          child: Container(
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: purple
                    ? const [Color(0xff6a35c8), Color(0xff481b94)]
                    : const [Color(0xffffe066), Color(0xffffb300)],
              ),
              boxShadow: [
                BoxShadow(
                  color: purple
                      ? const Color(0x66481b94)
                      : const Color(0x59ffb300),
                  offset: const Offset(0, 16),
                  blurRadius: 24,
                  spreadRadius: floating ? 0 : -4,
                ),
                BoxShadow(
                  color: purple
                      ? const Color(0xff26085c)
                      : const Color(0xffb86a00),
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Text(label,
                style: figmaText(18, 24, purple ? Colors.white : figmaPurple)),
          ),
        ),
      ),
    );
  }
}

class FigmaTabBar extends StatelessWidget {
  const FigmaTabBar(
      {super.key, required this.current, required this.onChanged, this.onQr});

  final String current;
  final VoidCallback? onQr;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final labels = [
      l.t('Главная', 'Басты бет'),
      l.t('Билеты', 'Билеттер'),
      l.t('Праздники', 'Мерекелер'),
      l.t('Профиль', 'Профиль'),
    ];
    final ids = ['home', 'ticket', 'gift', 'user'];
    final withQr = onQr != null;
    final bar = Container(
      padding: EdgeInsets.only(
          bottom: math.max(0.0, MediaQuery.paddingOf(context).bottom - 10)),
      decoration: BoxDecoration(
        color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: const [
          BoxShadow(
              color: Color(0x1f481b94), offset: Offset(0, -6), blurRadius: 24),
        ],
      ),
      child: SizedBox(
        height: math.max(63.0, 42 + MediaQuery.textScalerOf(context).scale(16)),
        child: Row(
          children: [
            if (withQr) const SizedBox(width: 10),
            for (var i = 0; i < ids.length; i++) ...[
              if (withQr && i == 2) const SizedBox(width: 62),
              if (withQr && (i == 1 || i == 3)) const SizedBox(width: 2),
              Expanded(child: _tab(context, i, ids, labels)),
            ],
            if (withQr) const SizedBox(width: 10),
          ],
        ),
      ),
    );
    if (!withQr) return bar;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        bar,
        Positioned(
          top: -23,
          left: 0,
          right: 0,
          child: Center(
            child: Semantics(
              button: true,
              label: 'QR',
              child: GestureDetector(
                onTap: onQr,
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                    ),
                    border: Border.all(
                        color: figmaIsDark(context)
                            ? figmaDarkSurface
                            : Colors.white,
                        width: 5),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x735a1fc8),
                          offset: Offset(0, 8),
                          blurRadius: 16,
                          spreadRadius: -2),
                    ],
                  ),
                  child: Stack(
                    children: [
                      for (final p in const [
                        Offset(15.5, 15.5),
                        Offset(32.5, 15.5),
                        Offset(15.5, 32.5),
                        Offset(32.5, 32.5),
                      ])
                        Positioned(
                          left: p.dx,
                          top: p.dy,
                          child: Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border:
                                  Border.all(color: Colors.white, width: 2.5),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tab(
      BuildContext context, int i, List<String> ids, List<String> labels) {
    final selected = current == ids[i];
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: () => onChanged(ids[i]),
        child: Column(
          children: [
            const SizedBox(height: 6),
            Container(
              width: 52,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? const Color(0xffffc21a) : Colors.transparent,
                borderRadius: BorderRadius.circular(15),
              ),
              child: SvgPicture.asset(
                'assets/images/figma_nav_${ids[i]}.svg',
                width: 24,
                height: 24,
                excludeFromSemantics: true,
                colorFilter: ColorFilter.mode(
                  selected ? figmaPurple : const Color(0xff6b6285),
                  BlendMode.srcIn,
                ),
              ),
            ),
            const SizedBox(height: 1),
            SizedBox(
              width: double.infinity,
              height: 16,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(labels[i],
                    maxLines: 1,
                    style: figmaText(
                        12,
                        16,
                        selected
                            ? (figmaIsDark(context)
                                ? figmaDarkHeading
                                : figmaPurple)
                            : figmaColor(context, figmaMuted),
                        weight: selected ? 600 : 500,
                        nunito: true)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FigmaRow extends StatelessWidget {
  const FigmaRow({
    super.key,
    required this.title,
    this.subtitle,
    this.image,
    this.imageAtEnd = false,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final String? image;
  final bool imageAtEnd;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x12481b94),
                  offset: Offset(0, 6),
                  blurRadius: 18,
                  spreadRadius: -2),
            ],
          ),
          child: Material(
            color: figmaSurface(context),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(16),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: imageAtEnd ? 104 : 76),
                child: Row(
                  children: [
                    if (image != null && !imageAtEnd) ...[
                      Image.asset(image!,
                          width: 60, height: 60, excludeFromSemantics: true),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Padding(
                        padding: imageAtEnd
                            ? const EdgeInsets.only(top: 9, bottom: 10)
                            : EdgeInsets.only(
                                left: image == null ? 18 : 0,
                                bottom: subtitle != null ? 13 : 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(title,
                                style: figmaText(
                                    17, 23, figmaColor(context, figmaInk),
                                    weight: 600, nunito: true)),
                            if (subtitle != null) const SizedBox(height: 2),
                            if (subtitle != null)
                              Text(subtitle!,
                                  style: figmaText(
                                      14, 20, figmaColor(context, figmaMuted),
                                      weight: 500, nunito: true)),
                          ],
                        ),
                      ),
                    ),
                    if (image != null && imageAtEnd)
                      Image.asset(image!,
                          width: 100, height: 88, excludeFromSemantics: true)
                    else if (trailing != null)
                      trailing!
                    else if (onTap != null && !imageAtEnd)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: SvgPicture.asset(
                            'assets/images/figma_chevron.svg',
                            width: 24,
                            height: 24,
                            excludeFromSemantics: true),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
