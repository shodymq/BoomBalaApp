// Kept under the existing name to avoid breaking callers. The navigation is a
// solid, cross-platform surface rather than a blurred iOS-style glass panel.

import 'package:flutter/material.dart';
import '../sk_design_tokens.dart';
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

    // Play Hub Polish: a surface bar with rounded top corners and a hairline
    // edge. The selected item lifts out of the bar in a purple disc. Labels
    // follow the system text size up to 1.3x (the bar has a fixed height and
    // each label scales down to fit instead of clipping).
    return MediaQuery(
      data: mq.copyWith(textScaler: mq.textScaler.clamp(maxScaleFactor: 1.3)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.elevated,
          border: Border(top: BorderSide(color: c.hairline)),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(SKRadius.nav),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(8, 6, 8, 6 + bottomInset),
          child: SizedBox(
            height: 68,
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
    final reduced = MediaQuery.disableAnimationsOf(context);
    final labelColor = active ? c.accent : c.inactive;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      excludeSemantics: true,
      child: InkResponse(
        key: ValueKey('nav-${item.id}'),
        onTap: onTap,
        radius: 36,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SKSpacing.tapTarget),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              Align(
                alignment: Alignment.bottomCenter,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    item.label,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: SKTextStyles.nav.copyWith(
                      color: labelColor,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ),
              // Icon: inline when idle, lifted into a purple disc when
              // selected. Reduced motion keeps position and scale fixed.
              AnimatedPositioned(
                duration: reduced ? Duration.zero : SKMotion.base,
                curve: SKMotion.curve,
                top: active ? -10 : 8,
                left: 0,
                right: 0,
                child: Center(
                  child: AnimatedContainer(
                    duration: reduced ? Duration.zero : SKMotion.base,
                    curve: SKMotion.curve,
                    width: active ? 44 : 28,
                    height: active ? 44 : 28,
                    decoration: BoxDecoration(
                      color: active ? c.cta : Colors.transparent,
                      shape: BoxShape.circle,
                      border: active
                          ? Border.all(color: c.elevated, width: 3)
                          : null,
                    ),
                    child: Icon(
                      item.icon,
                      size: 24,
                      color: active ? c.onSlab : c.inactive,
                    ),
                  ),
                ),
              ),
            ],
          ),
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
              width: 60,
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
                        color: c.sunEdge,
                        borderRadius: BorderRadius.circular(SKRadius.pill),
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 120),
                    left: 0,
                    right: 0,
                    top: _down ? 2 : 0,
                    height: 36,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.sun,
                        borderRadius: BorderRadius.circular(SKRadius.pill),
                      ),
                      child: Icon(widget.item.icon, size: 22, color: c.onSun),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 3),
            Text(
              widget.item.label,
              maxLines: 1,
              style: SKTextStyles.nav.copyWith(
                color: c.textPrimary,
                fontWeight: FontWeight.w900,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
