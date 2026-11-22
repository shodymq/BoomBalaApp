import 'package:flutter/material.dart';

import '../sk_theme.dart';

/// Page background. Kept under its old name for callers; boombala.kz uses a
/// flat paper surface, so there are no blobs or star dust anymore.
class StarKidsCosmicCanvas extends StatelessWidget {
  const StarKidsCosmicCanvas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: SKTheme.of(context).colors.bg,
      child: SizedBox.expand(child: child),
    );
  }
}
