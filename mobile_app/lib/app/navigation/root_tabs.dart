import 'package:flutter/widgets.dart';

import '../config/app_environment.dart';
import '../../features/tickets/presentation/models/tickets_page_args.dart';
import '../router/app_routes.dart';

/// The four bottom-bar destinations. The QR button opens the quick-actions sheet and is not a destination.
enum RootTab { home, tickets, birthdays, profile }

/// The root route name that opens a root destination, or null when [routeName] is not a root destination.
RootTab? rootTabForRoute(String? routeName) {
  return switch (routeName) {
    AppRoutes.home => RootTab.home,
    AppRoutes.tickets => RootTab.tickets,
    AppRoutes.birthdays => RootTab.birthdays,
    AppRoutes.profile => RootTab.profile,
    _ => null,
  };
}

/// Current root destination. The shell registers itself while it is mounted; there is one shell per authenticated
/// session, so a root destination is switched inside it instead of pushed.
class RootTabs extends ChangeNotifier {
  RootTabs._();

  static final RootTabs instance = RootTabs._();

  RootTab _current = RootTab.home;
  TicketsSection? _ticketsSection;
  bool _shellActive = false;

  RootTab get current => _current;

  /// The section the tickets destination opens on. Changing it rebuilds that destination once.
  TicketsSection get ticketsSection => _ticketsSection ?? TicketsSection.tickets;

  bool get shellActive => _shellActive;

  void attachShell() => _shellActive = true;

  void detachShell() => _shellActive = false;

  /// Sets the destination without notifying, for the shell's first build.
  void setInitial(RootTab tab, {TicketsSection? ticketsSection}) {
    _current = tab;
    _ticketsSection = ticketsSection;
  }

  void select(RootTab tab, {TicketsSection? ticketsSection}) {
    final sectionChanged = ticketsSection != null && ticketsSection != _ticketsSection;
    if (tab == _current && !sectionChanged) return;
    _current = tab;
    if (ticketsSection != null) _ticketsSection = ticketsSection;
    notifyListeners();
  }
}

/// Opens a route name from anywhere. A root destination switches the shell and clears the routes above it; any other
/// route is pushed as before.
void openRootRoute(
  NavigatorState navigator,
  String routeName, {
  Object? arguments,
}) {
  final tab = rootTabForRoute(routeName);
  if (tab == null || AppEnvironment.useV1Root) {
    navigator.pushNamed(routeName, arguments: arguments);
    return;
  }

  final ticketsSection = arguments is TicketsPageArgs ? arguments.initialSection : null;
  if (RootTabs.instance.shellActive) {
    // Pop to the shell route (the topmost root-named route). Do not pop to the first route: with an initial route,
    // Flutter keeps the '/' route below the shell.
    navigator.popUntil((route) => rootTabForRoute(route.settings.name) != null);
    RootTabs.instance.select(tab, ticketsSection: ticketsSection);
    return;
  }
  // First destination of the session: start the shell with this destination selected.
  navigator.pushNamedAndRemoveUntil(
    routeName,
    (_) => false,
    arguments: arguments,
  );
}
