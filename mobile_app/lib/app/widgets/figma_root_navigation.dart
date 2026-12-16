import 'package:flutter/material.dart';

import '../../core/figma/figma_screen.dart';
import '../router/app_routes.dart';

class FigmaRootNavigation extends StatelessWidget {
  const FigmaRootNavigation({super.key, required this.current});

  final String current;

  @override
  Widget build(BuildContext context) => FigmaTabBar(
        current: current,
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
