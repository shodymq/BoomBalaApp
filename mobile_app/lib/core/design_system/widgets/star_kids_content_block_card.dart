import 'package:flutter/material.dart';

import '../sk_color_scheme.dart';
import '../sk_design_tokens.dart';
import '../sk_theme.dart';
import 'star_kids_motion.dart';

class StarKidsContentBlockCard extends StatelessWidget {
  const StarKidsContentBlockCard({
    super.key,
    required this.title,
    required this.body,
    this.label,
    this.revealDelay = Duration.zero,
  });

  final String title;
  final String body;
  final String? label;
  final Duration revealDelay;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final compact = MediaQuery.sizeOf(context).width < 380;

    return StarKidsReveal(
      delay: revealDelay,
      child: Container(
        padding: EdgeInsets.all(compact ? SKSpacing.x4 : SKSpacing.x5),
        decoration: BoxDecoration(
          color: c.sunSoft,
          borderRadius: BorderRadius.circular(SKRadius.xl),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SKSpacing.x3,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.sun,
                  borderRadius: BorderRadius.circular(SKRadius.pill),
                ),
                child: Text(
                  label!,
                  style: SKTextStyles.nav.copyWith(
                    color: c.onSun,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(height: SKSpacing.x3),
            ],
            Text(
              title,
              style: SKTextStyles.h1
                  .copyWith(color: SKTheme.of(context).colors.textPrimary),
            ),
            const SizedBox(height: SKSpacing.x2),
            Text(
              body,
              style: SKTextStyles.body
                  .copyWith(color: SKTheme.of(context).colors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}
