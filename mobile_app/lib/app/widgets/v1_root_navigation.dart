import 'package:flutter/material.dart';

import '../../core/design_system/widgets/glass_bottom_nav.dart';
import '../router/app_routes.dart';

class V1RootNavigation extends StatelessWidget {
  const V1RootNavigation({
    super.key,
    required this.current,
    required this.child,
    this.onNavigate,
  });

  static const items = <GlassNavItem>[
    GlassNavItem(id: 'home', icon: Icons.home_rounded, label: 'Главная'),
    GlassNavItem(id: 'birthdays', icon: Icons.cake_rounded, label: 'Праздники'),
    GlassNavItem(
        id: 'promotions', icon: Icons.local_offer_rounded, label: 'Акции'),
    GlassNavItem(id: 'profile', icon: Icons.person_rounded, label: 'Профиль'),
  ];

  final String current;
  final Widget child;
  final ValueChanged<String>? onNavigate;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: child,
      bottomNavigationBar: GlassBottomNav(
        items: items,
        value: current,
        onChanged: (id) {
          onNavigate?.call(id);
          if (onNavigate == null && id != current) {
            Navigator.of(context).pushReplacementNamed(_routeFor(id));
          }
        },
      ),
    );
  }

  static String _routeFor(String id) {
    return switch (id) {
      'birthdays' => AppRoutes.birthdays,
      'promotions' => AppRoutes.promotions,
      'profile' => AppRoutes.profile,
      _ => AppRoutes.home,
    };
  }
}
