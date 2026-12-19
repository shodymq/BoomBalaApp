import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../sk_design_tokens.dart';
import '../sk_theme.dart';

class StarKidsBottomCtaBar extends StatelessWidget {
  const StarKidsBottomCtaBar({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Scaffold keeps bottomNavigationBar at the screen bottom, under the
    // keyboard. The bar therefore lifts itself by the keyboard inset. The
    // inset is the keyboard height measured from the screen bottom and
    // already includes the home-indicator area, so use max(), not a sum:
    // closed keyboard -> safe-area padding, open keyboard -> keyboard inset.
    // Scaffold sizes the body by max(viewInsets, bar height), so the inset is
    // not applied twice. The system animates the inset per frame; no extra
    // animation is layered on top (nothing extra to disable for Reduce Motion).
    final bottomInset = math.max(media.padding.bottom, media.viewInsets.bottom);
    final c = SKTheme.of(context).colors;

    return Container(
      decoration: BoxDecoration(
        color: c.elevated,
        border: Border(
          top: BorderSide(color: c.hairline, width: 0.5),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        SKSpacing.x5,
        SKSpacing.x2,
        SKSpacing.x5,
        bottomInset + SKSpacing.x2,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(SKRadius.xl),
        child: child,
      ),
    );
  }
}
