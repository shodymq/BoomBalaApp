import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/config/app_environment.dart';
import '../../core/design_system/motion/bb_motion.dart';
import '../../core/design_system/widgets/glass_bottom_nav.dart';
import '../../core/l10n/app_l10n.dart';
import '../router/app_routes.dart';
import 'star_kids_quick_actions_sheet.dart';

/// Persistent navigation shared by the authenticated root destinations.
class StarKidsRootNavigation extends StatefulWidget {
  const StarKidsRootNavigation({super.key, required this.current});

  final String current;

  @override
  State<StarKidsRootNavigation> createState() => _StarKidsRootNavigationState();
}

class _StarKidsRootNavigationState extends State<StarKidsRootNavigation> {
  /// MVP: Главная / Цены / Праздники / Профиль. Tickets and the QR centre
  /// button belong to the commerce features and appear only when those are
  /// enabled; their code is kept.
  List<GlassNavItem> _items(AppL10n l) => <GlassNavItem>[
        GlassNavItem(
            id: 'home',
            icon: Icons.home_rounded,
            label: l.t('Главная', 'Басты')),
        GlassNavItem(
            id: 'prices',
            icon: Icons.sell_rounded,
            label: l.t('Цены', 'Бағалар')),
        if (AppEnvironment.onlinePaymentsEnabled) ...[
          GlassNavItem(
            id: 'tickets',
            icon: Icons.confirmation_num_rounded,
            label: l.t('Билеты', 'Билеттер'),
          ),
          const GlassNavItem(
            id: 'actions',
            icon: Icons.qr_code_rounded,
            label: 'QR',
            prominent: true,
          ),
        ],
        GlassNavItem(
            id: 'birthdays',
            icon: Icons.cake_rounded,
            label: l.t('Праздники', 'Мерекелер')),
        GlassNavItem(
            id: 'profile',
            icon: Icons.person_rounded,
            label: l.t('Профиль', 'Профиль')),
      ];

  @override
  Widget build(BuildContext context) {
    RootTabCoordinator.syncCurrent(widget.current);
    return GlassBottomNav(
      items: _items(AppL10n.of(context)),
      value: widget.current,
      onChanged: (id) => unawaited(_open(context, id)),
    );
  }

  Future<void> _open(BuildContext context, String id) async {
    if (id == 'actions') {
      BBHaptics.selection();
      await showStarKidsQuickActionsSheet(context);
      return;
    }
    if (RootTabCoordinator.request(Navigator.of(context), id)) {
      BBHaptics.selection();
    }
  }
}

/// Serialises tab switches without dropping taps: while a tab route is still
/// fading in, the LAST requested tab is remembered and opened as soon as the
/// transition ends. Every switch is a `pushReplacementNamed`, so the stack
/// never grows, and intermediate taps never produce extra routes.
@visibleForTesting
abstract final class RootTabCoordinator {
  static void reset() {
    _current = null;
    _pending = null;
    _busy = false;
  }

  static String? _current;
  static String? _pending;
  static bool _busy = false;

  static void syncCurrent(String id) {
    if (!_busy) _current = id;
  }

  /// Returns true when the request changed (or queued) a destination.
  static bool request(NavigatorState navigator, String id) {
    if (_busy) {
      // Latest intent wins; asking for where we already are clears it.
      _pending = id == _current ? null : id;
      return _pending != null;
    }
    if (id == _current) return false;
    _start(navigator, id);
    return true;
  }

  static void _start(NavigatorState navigator, String id) {
    final route = switch (id) {
      'home' => AppRoutes.home,
      'prices' => AppRoutes.prices,
      'tickets' => AppRoutes.tickets,
      'birthdays' => AppRoutes.birthdays,
      'profile' => AppRoutes.profile,
      _ => null,
    };
    if (route == null || !navigator.mounted) return;
    _busy = true;
    _current = id;
    unawaited(navigator.pushReplacementNamed(route));
    Timer(BBMotion.tabSwitch + const Duration(milliseconds: 40), () {
      _busy = false;
      final next = _pending;
      _pending = null;
      if (next != null && next != _current) _start(navigator, next);
    });
  }
}
