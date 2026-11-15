import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design_system/widgets/glass_bottom_nav.dart';
import '../router/app_routes.dart';
import 'star_kids_quick_actions_sheet.dart';
import '../navigation/root_tabs.dart';

/// Persistent navigation shared by the authenticated root destinations.
class StarKidsRootNavigation extends StatefulWidget {
  const StarKidsRootNavigation({super.key, required this.current});

  final String current;

  @override
  State<StarKidsRootNavigation> createState() => _StarKidsRootNavigationState();
}

class _StarKidsRootNavigationState extends State<StarKidsRootNavigation> {
  static const items = <GlassNavItem>[
    GlassNavItem(id: 'home', icon: Icons.home_rounded, label: 'Главная'),
    GlassNavItem(
      id: 'tickets',
      icon: Icons.confirmation_num_rounded,
      label: 'Билеты',
    ),
    GlassNavItem(
      id: 'actions',
      icon: Icons.qr_code_rounded,
      label: 'QR',
      prominent: true,
    ),
    GlassNavItem(id: 'birthdays', icon: Icons.cake_rounded, label: 'Праздники'),
    GlassNavItem(id: 'profile', icon: Icons.person_rounded, label: 'Профиль'),
  ];

  @override
  Widget build(BuildContext context) {
    return GlassBottomNav(
      items: items,
      value: widget.current,
      onChanged: (id) => _open(context, id),
    );
  }

  void _open(BuildContext context, String id) {
    if (id == widget.current) return;
    if (id == 'actions') {
      unawaited(showStarKidsQuickActionsSheet(context));
      return;
    }
    final route = switch (id) {
      'home' => AppRoutes.home,
      'tickets' => AppRoutes.tickets,
      'birthdays' => AppRoutes.birthdays,
      'profile' => AppRoutes.profile,
      _ => null,
    };
    if (route != null) {
      // Switches the shell in place: no transition and no reload of the destination.
      openRootRoute(Navigator.of(context), route);
    }
  }
}
