import 'package:flutter/material.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';

/// Loyalty program screen, Figma 26:152. [balance] stays null until the
/// bonus system is connected; the screen then shows the "unavailable" state.
class FigmaBonusesPage extends StatelessWidget {
  const FigmaBonusesPage({
    super.key,
    required this.onBack,
    required this.onHome,
    this.balance,
  });

  final VoidCallback onBack;
  final VoidCallback onHome;
  final int? balance;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final dark = figmaIsDark(context);
    return FigmaScreen(
      titleTop: 57,
      title: l.t('Бонусы', 'Бонустар'),
      onBack: onBack,
      footer: FigmaFooter(
        floating: true,
        purple: true,
        label: l.t('На главную', 'Басты бетке'),
        onPressed: onHome,
      ),
      body: SingleChildScrollView(
        child: SizedBox(
          height: 540,
          child: Stack(
            children: [
              Positioned(
                top: 6,
                left: 90,
                child: Image.asset('assets/images/figma_party_trophy.png',
                    width: 210, height: 210, excludeFromSemantics: true),
              ),
              Positioned(
                top: 236,
                left: 24,
                right: 24,
                child: Text(l.t('Программа лояльности', 'Адалдық бағдарламасы'),
                    textAlign: TextAlign.center,
                    style: figmaText(26, 32,
                        dark ? figmaDarkHeading : const Color(0xff3a1380))),
              ),
              Positioned(
                top: 299,
                left: 24,
                right: 24,
                child: Text(
                    l.t('Баланс и правила начисления появятся после подключения системы бонусов.',
                        'Бонус жүйесі қосылған соң баланс пен жинақтау ережелері осында көрінеді.'),
                    textAlign: TextAlign.center,
                    style: figmaText(15, 21, figmaColor(context, figmaMuted),
                        weight: 500, nunito: true)),
              ),
              Positioned(
                top: 397,
                left: 24,
                right: 24,
                height: 92,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: dark ? figmaDarkSurface : const Color(0xfff5f5f6),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        left: 14,
                        top: 9,
                        child: Text(balance == null ? '—' : '$balance',
                            style: figmaText(
                                31,
                                37,
                                dark
                                    ? figmaDarkHeading
                                    : const Color(0xff3a1380))),
                      ),
                      Positioned(
                        left: 14,
                        top: 53,
                        child: Text(
                            balance == null
                                ? l.t('Баланс пока недоступен',
                                    'Баланс әзірге көрінбейді')
                                : l.t('Ваш баланс', 'Сіздің балансыңыз'),
                            style: figmaText(
                                14, 20, figmaColor(context, figmaMuted),
                                weight: 500, nunito: true)),
                      ),
                    ],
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
