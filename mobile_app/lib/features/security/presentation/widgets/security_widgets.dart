import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';

/// Titled group of rows. Wraps and scrolls at 320dp / 1.5x text.
class SecuritySectionCard extends StatelessWidget {
  const SecuritySectionCard({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: SK.s4),
      child: Container(
        padding: const EdgeInsets.all(SK.s4),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(SKRadius.md),
          border: Border.all(color: c.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: SKTextStyles.h3.copyWith(color: c.textPrimary),
              ),
            ),
            const SizedBox(height: SK.s2),
            ...children,
          ],
        ),
      ),
    );
  }
}

class SecurityNote extends StatelessWidget {
  const SecurityNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: SK.s2),
      child: Text(
        text,
        style: SKTextStyles.body.copyWith(color: c.textSecondary),
      ),
    );
  }
}
