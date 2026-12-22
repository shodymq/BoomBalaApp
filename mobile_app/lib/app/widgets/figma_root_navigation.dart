import 'package:flutter/material.dart';

import '../../core/figma/figma_screen.dart';
import '../router/app_routes.dart';

class FigmaRootNavigation extends StatelessWidget {
  const FigmaRootNavigation({super.key, required this.current, this.onQr});

  final String current;

  /// Shows the Figma home QR button between the tabs when provided.
  final VoidCallback? onQr;

  @override
  Widget build(BuildContext context) => FigmaTabBar(
        current: current,
        onQr: onQr,
        onChanged: (id) {
          if (id == current) return;
          final route = switch (id) {
            'home' => AppRoutes.home,
            'ticket' => AppRoutes.tickets,
            'gift' => AppRoutes.birthdays,
            'user' => AppRoutes.profile,
            _ => null,
          };
          if (route != null) {
            Navigator.of(context).pushReplacementNamed(route);
          }
        },
      );
}
