import 'package:flutter/material.dart';

import '../l10n/app_l10n.dart';
import 'figma_screen.dart';

const figmaDarkBackground = Color(0xff120e24);
const figmaDarkHeading = Color(0xffe9e1ff);

class FigmaFailureState extends StatelessWidget {
  const FigmaFailureState({
    super.key,
    required this.offline,
    required this.onRetry,
  });

  final bool offline;
  final VoidCallback onRetry;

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
