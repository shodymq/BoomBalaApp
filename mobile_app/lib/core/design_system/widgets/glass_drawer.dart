// GlassDrawer — 84%-width side drawer for secondary navigation.
// Heavy blur + high opacity so content behind stays partially visible.

import 'package:flutter/material.dart';
import '../sk_color_scheme.dart';
import '../sk_design_tokens.dart';
import '../sk_theme.dart';

class GlassDrawer extends StatelessWidget {
  final Widget child;
  const GlassDrawer({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final w = MediaQuery.of(context).size.width * 0.84;
    return SizedBox(
      width: w,
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          topRight: Radius.circular(SKRadius.xl),
          bottomRight: Radius.circular(SKRadius.xl),
        ),
        // Solid paper surface like the site; no blur.
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.bg,
            border: Border(right: BorderSide(color: c.hairline)),
          ),
          child: SafeArea(child: child),
        ),
      ),
    );
  }
}

/// Tappable row inside GlassDrawer.
class GlassDrawerRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final String? badge;
  final VoidCallback? onTap;

  const GlassDrawerRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.badge,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(SKRadius.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(SKRadius.md),
                    ),
                    child: Icon(icon, size: 19, color: c.accent),
                  ),
                  const SizedBox(width: SKSpacing.x3),
                  Expanded(
                    child: Text(
                      label,
                      style: SKTextStyles.h3.copyWith(
                        fontSize: 16,
                        color: SKTheme.of(context).colors.textPrimary,
                      ),
                    ),
                  ),
                  if (value != null)
                    Text(
                      value!,
                      style: SKTextStyles.small.copyWith(color: c.textTertiary),
                    ),
                  if (badge != null)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: BorderRadius.circular(SKRadius.pill),
                      ),
                      child: Text(
                        badge!,
                        style: SKTextStyles.micro.copyWith(color: c.accent),
                      ),
                    ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: c.textTertiary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
