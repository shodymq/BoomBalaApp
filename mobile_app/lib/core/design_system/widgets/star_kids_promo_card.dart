import 'package:flutter/material.dart';

import '../sk_color_scheme.dart';
import '../sk_design_tokens.dart';
import '../sk_theme.dart';
import 'primary_button.dart';
import 'star_kids_media_image.dart';
import 'star_kids_motion.dart';

class StarKidsPromoCard extends StatelessWidget {
  const StarKidsPromoCard({
    super.key,
    required this.title,
    required this.description,
    required this.imagePath,
    required this.badgeLabel,
    this.onTap,
    this.actionLabel = 'Посмотреть',
    this.revealDelay = Duration.zero,
  });

  final String title;
  final String description;
  final String imagePath;
  final String badgeLabel;
  final VoidCallback? onTap;
  final String actionLabel;
  final Duration revealDelay;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;

    return StarKidsReveal(
      delay: revealDelay,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(SKRadius.xl),
          border: Border.all(color: c.hairline),
          boxShadow: SKShadows.soft,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(SKRadius.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 19 / 10,
                    child: StarKidsMediaImage(
                      source: imagePath,
                      fallbackSource: 'assets/images/promo_hero.jpg',
                    ),
                  ),
                  if (badgeLabel.trim().isNotEmpty)
                    Positioned(
                      left: SKSpacing.x3,
                      top: SKSpacing.x3,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: SKSpacing.x3,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: c.sun,
                          borderRadius: BorderRadius.circular(SKRadius.pill),
                        ),
                        child: Text(
                          badgeLabel,
                          style: SKTextStyles.nav.copyWith(
                            color: c.onSun,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(SKSpacing.x5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: SKTextStyles.h1.copyWith(
                          color: SKTheme.of(context).colors.textPrimary),
                    ),
                    const SizedBox(height: SKSpacing.x2),
                    Text(
                      description,
                      style: SKTextStyles.body.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: SKSpacing.x4),
                    PrimaryButton(
                      label: actionLabel,
                      size: SKButtonSize.md,
                      onPressed: onTap,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
