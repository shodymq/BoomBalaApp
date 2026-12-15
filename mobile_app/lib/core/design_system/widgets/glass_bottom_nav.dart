// Kept under the existing name to avoid breaking callers. The navigation is a
// solid, cross-platform surface rather than a blurred iOS-style glass panel.

import 'package:flutter/material.dart';
import '../motion/bb_motion.dart';
import '../sk_design_tokens.dart';
import '../sk_color_scheme.dart';
import '../sk_theme.dart';

class GlassNavItem {
  final String id;
  final IconData icon;
  final String label;
  final bool prominent;
  const GlassNavItem({
    required this.id,
    required this.icon,
    required this.label,
    this.prominent = false,
  });
}

class GlassBottomNav extends StatelessWidget {
  final List<GlassNavItem> items;
  final String value;
  final ValueChanged<String> onChanged;

  const GlassBottomNav({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final mq = MediaQuery.of(context);
    final bottomInset = mq.padding.bottom;

    // Site header language: solid paper surface with a hairline `line` edge.
    // Bars keep a fixed height, so labels follow system text size only up to 1.15x.
    return MediaQuery(
      data: mq.copyWith(textScaler: mq.textScaler.clamp(maxScaleFactor: 1.15)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: SKShadows.soft,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, 6, 8, 6 + bottomInset),
          child: SizedBox(
            height: 64,
            child: Row(
              children: items
                  .map(
                    (it) => Expanded(
                      child: it.prominent
                          ? _QrBtn(item: it, onTap: () => onChanged(it.id))
                          : _NavBtn(
                              item: it,
                              active: it.id == value,
                              onTap: () => onChanged(it.id),
                            ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  final GlassNavItem item;
  final bool active;
  final VoidCallback onTap;

  const _NavBtn({
    required this.item,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final color = active ? c.accent : c.textSecondary;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: InkResponse(
        onTap: onTap,
        radius: 36,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: BBMotion.adapt(context, SKMotion.fast),
              curve: SKMotion.curve,
              width: 56,
              height: 30,
              decoration: BoxDecoration(
                color: active ? c.sun : Colors.transparent,
                borderRadius: BorderRadius.circular(SKRadius.pill),
              ),
              child: Icon(item.icon, size: 24, color: color),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.label,
                maxLines: 1,
                textAlign: TextAlign.center,
                style: SKTextStyles.nav.copyWith(
                  color: color,
                  fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centre action: yellow pill with the hard edge, like the site header CTA.
class _QrBtn extends StatefulWidget {
  final GlassNavItem item;
  final VoidCallback onTap;
  const _QrBtn({required this.item, required this.onTap});

  @override
  State<_QrBtn> createState() => _QrBtnState();
}

class _QrBtnState extends State<_QrBtn> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Semantics(
      button: true,
      label: widget.item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 48,
              height: 40,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 4,
                    height: 36,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: SKColors.brandDeep,
                        borderRadius: BorderRadius.circular(SKRadius.pill),
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                      duration: BBMotion.adapt(context, BBMotion.press),
                    left: 0,
                    right: 0,
                      top: _down && !BBMotion.reduced(context) ? 2 : 0,
                    height: 36,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [SKColors.brandTop, SKColors.brandBottom],
                        ),
                        border: Border.all(color: Colors.white, width: 3),
                        borderRadius: BorderRadius.circular(SKRadius.pill),
                      ),
                      child:
                          Icon(widget.item.icon, size: 24, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.item.label,
                maxLines: 1,
                style: SKTextStyles.nav.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w900,
                  fontSize: 11.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
