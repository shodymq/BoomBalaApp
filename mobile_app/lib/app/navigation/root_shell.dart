import 'package:flutter/material.dart';

import '../../features/birthdays/presentation/pages/birthdays_page.dart';
import '../../features/home/presentation/pages/home_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/tickets/presentation/models/tickets_page_args.dart';
import '../../features/tickets/presentation/pages/tickets_page.dart';
import 'root_tabs.dart';

/// Keeps the four bottom-bar destinations alive in one stack, so switching is instant and each screen keeps its scroll
/// position, loaded data and state. A destination is built the first time it is opened.
class RootShell extends StatefulWidget {
  const RootShell({
    super.key,
    required this.initialTab,
    this.ticketsSection,
    this.pageBuilder,
  });

  final RootTab initialTab;
  final TicketsSection? ticketsSection;

  /// Test seam: replaces the real destination pages.
  final Widget Function(RootTab tab)? pageBuilder;

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  final Set<RootTab> _visited = <RootTab>{};

  @override
  void initState() {
    super.initState();
    RootTabs.instance.setInitial(
      widget.initialTab,
      ticketsSection: widget.ticketsSection,
    );
    RootTabs.instance.attachShell();
    RootTabs.instance.addListener(_onTabsChanged);
  }

  @override
  void dispose() {
    RootTabs.instance.removeListener(_onTabsChanged);
    RootTabs.instance.detachShell();
    super.dispose();
  }

  void _onTabsChanged() {
    if (mounted) setState(() {});
  }

  Widget _pageFor(RootTab tab) {
    final builder = widget.pageBuilder;
    if (builder != null) return builder(tab);
    return switch (tab) {
      RootTab.home => const HomePage(),
      RootTab.tickets => TicketsPage(
          // A new section means the caller asked for a different starting view: rebuild that destination.
          key: ValueKey('tickets-${RootTabs.instance.ticketsSection.name}'),
          initialSection: RootTabs.instance.ticketsSection,
        ),
      RootTab.birthdays => const BirthdaysPage(),
      RootTab.profile => const ProfilePage(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final current = RootTabs.instance.current;
    _visited.add(current);
    return IndexedStack(
      index: current.index,
      children: [
        for (final tab in RootTab.values)
          _visited.contains(tab) ? _pageFor(tab) : const SizedBox.shrink(),
      ],
    );
  }
}
