import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../domain/promotion_offer.dart';

const _promoColors = [
  [Color(0xffffe680), Color(0xffffb300)],
  [Color(0xffff8fc3), Color(0xffd8408f)],
  [Color(0xff9a5bff), Color(0xff5a1fc8)],
  [Color(0xff4fd1ff), Color(0xff2a7fd6)],
];

String? promoArtwork(String title) {
  final name = title.trim().toLowerCase().replaceAll('\n', ' ');
  return switch (name) {
    '−30% на праздники' ||
    '-30% на праздники' ||
    'праздники в будни' =>
      'assets/images/figma_promo_gift.png',
    'многодетным семьям' => 'assets/images/figma_promo_heart.png',
    'именинникам' => 'assets/images/figma_promo_cake.png',
    'особенные дети' => 'assets/images/figma_promo_balloons.png',
    _ => null,
  };
}

class FigmaPromoCard extends StatelessWidget {
  const FigmaPromoCard({
    super.key,
    required this.offer,
    required this.index,
    required this.onTap,
  });

  final PromotionOffer offer;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _promoColors[index % _promoColors.length];
    final art = promoArtwork(offer.title);
    final ink = index % _promoColors.length == 0 ? figmaPurple : Colors.white;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: index == 0 ? 152 : 140),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors,
            ),
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: colors.last.withValues(alpha: .28),
                offset: const Offset(0, 8),
                blurRadius: 22,
                spreadRadius: -4,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final artSize = art == null
                    ? 0.0
                    : (constraints.maxWidth * .38).clamp(0.0, 142.0);
                return Stack(
                  children: [
                    if (art != null)
                      Positioned(
                        right: 6,
                        top: 6,
                        child: Image.asset(art,
                            width: artSize,
                            height: artSize,
                            excludeFromSemantics: true),
                      ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, 20, artSize + 12, 18),
                      child: ConstrainedBox(
                        constraints:
                            BoxConstraints(minHeight: index == 0 ? 114 : 102),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(offer.title,
                                style:
                                    figmaText(index == 2 ? 24 : 26, 31, ink)),
                            if (offer.badgeLabel.isNotEmpty)
                              Text(offer.badgeLabel,
                                  style: figmaText(14, 20, ink,
                                      weight: 700, nunito: true)),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class FigmaPromotionDetail extends StatelessWidget {
  const FigmaPromotionDetail({
    super.key,
    required this.offer,
    required this.onBack,
    this.onAction,
  });

  final PromotionOffer offer;
  final VoidCallback onBack;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final art = promoArtwork(offer.title);
    final footer = onAction == null || offer.ctaLabel.isEmpty
        ? null
        : FigmaFooter(label: offer.ctaLabel, onPressed: onAction);
    final description = Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        children: [
          if (offer.badgeLabel.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(offer.badgeLabel,
                  style: figmaText(26, 32, Colors.white)),
            ),
            const SizedBox(height: 16),
          ],
          Text(offer.description,
              textAlign: TextAlign.center,
              style: figmaText(26, 32,
                  figmaIsDark(context) ? figmaDarkHeading : figmaPurple)),
        ],
      ),
    );
    if (art == null) {
      return FigmaScreen(
        boldBack: true,
        title: offer.title,
        onBack: onBack,
        footer: footer,
        body: SingleChildScrollView(child: description),
      );
    }
    final top =
        (MediaQuery.paddingOf(context).top - 44).clamp(0.0, double.infinity);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor:
            figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
        bottomNavigationBar: footer,
        body: SingleChildScrollView(
          child: Column(
            children: [
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(40)),
                  child: Container(
                    width: double.infinity,
                    height: 300 + top,
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xffffc21a), Color(0xffff8e1f)],
                      ),
                    ),
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Image.asset(art,
                            width: 240,
                            height: 240,
                            excludeFromSemantics: true),
                        Positioned(
                          top: 44 + top,
                          left: 8,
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
                                    'assets/images/figma_back_bold.svg',
                                    width: 24,
                                    height: 24,
                                    excludeFromSemantics: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 56 + top,
                          left: 56,
                          right: 16,
                          child: Text(offer.title,
                              style: figmaText(22, 28, Colors.white)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              description,
            ],
          ),
        ),
      ),
    );
  }
}
