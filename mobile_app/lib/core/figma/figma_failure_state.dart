import 'package:flutter/material.dart';

import '../l10n/app_l10n.dart';
import 'figma_screen.dart';

class FigmaFailureState extends StatelessWidget {
  const FigmaFailureState({
    super.key,
    required this.offline,
    required this.onRetry,
    this.onSupport,
  });

  final bool offline;
  final VoidCallback onRetry;
  final VoidCallback? onSupport;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: dark ? figmaDarkBackground : figmaBackground,
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 52, 24, 16),
              child: Column(
                children: [
                  Image.asset(
                    offline
                        ? 'assets/images/figma_state_offline.png'
                        : 'assets/images/figma_state_error.png',
                    width: 244,
                    height: 238,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                  const SizedBox(height: 17),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      offline
                          ? l.t('Нет соединения', 'Интернет жоқ')
                          : l.t('Не удалось загрузить', 'Жүктелмеді'),
                      textAlign: TextAlign.center,
                      style: figmaText(
                          28, 34, dark ? figmaDarkHeading : figmaPurple),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!offline && onSupport != null) ...[
            FigmaFooter(
              floating: true,
              bottomPadding: 0,
              label: l.retry,
              purple: true,
              onPressed: onRetry,
            ),
            SafeArea(
              top: false,
              minimum: const EdgeInsets.only(bottom: 68),
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextButton(
                  onPressed: onSupport,
                  child: Text(
                    l.t('Обратиться в поддержку', 'Қолдау қызметіне жүгіну'),
                    style: figmaText(
                      15,
                      21,
                      dark ? figmaDarkHeading : figmaPurple,
                      weight: 500,
                      nunito: true,
                    ),
                  ),
                ),
              ),
            ),
          ] else
            Padding(
              padding: EdgeInsets.only(bottom: offline ? 0 : 68),
              child: FigmaFooter(
                floating: true,
                label: l.retry,
                purple: true,
                onPressed: onRetry,
              ),
            ),
        ],
      ),
    );
  }
}
