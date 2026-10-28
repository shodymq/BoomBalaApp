import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/navigation/root_shell.dart';
import 'package:star_kids_mobile/app/navigation/root_tabs.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';

/// A destination that counts how many times its state was created, so a test can see reloads.
class _CountingPage extends StatefulWidget {
  const _CountingPage({required this.tab, required this.counts});

  final RootTab tab;
  final Map<RootTab, int> counts;

  @override
  State<_CountingPage> createState() => _CountingPageState();
}

class _CountingPageState extends State<_CountingPage> {
  @override
  void initState() {
    super.initState();
    widget.counts[widget.tab] = (widget.counts[widget.tab] ?? 0) + 1;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Text('page-${widget.tab.name}'),
          TextButton(
            key: ValueKey('open-profile-${widget.tab.name}'),
            onPressed: () => openRootRoute(Navigator.of(context), AppRoutes.profile),
            child: const Text('to profile'),
          ),
          TextButton(
            key: ValueKey('push-menu-${widget.tab.name}'),
            onPressed: () => Navigator.of(context).pushNamed(AppRoutes.menu),
            child: const Text('push menu'),
          ),
        ],
      ),
    );
  }
}

void main() {
  late Map<RootTab, int> counts;

  setUp(() {
    counts = {};
  });

  /// Mirrors production: the shell is a named route reached through initialRoute, with '/' underneath it.
  Widget app({RootTab initial = RootTab.home}) {
    return MaterialApp(
      initialRoute: AppRoutes.home,
      onGenerateRoute: (settings) {
        if (settings.name == '/') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const SizedBox.shrink(),
          );
        }
        if (settings.name == AppRoutes.home) {
          return PageRouteBuilder<void>(
            settings: settings,
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, __, ___) => RootShell(
              initialTab: initial,
              pageBuilder: (tab) => _CountingPage(tab: tab, counts: counts),
            ),
          );
        }
        if (settings.name == AppRoutes.menu) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(body: Text('inner-menu')),
          );
        }
        return null;
      },
    );
  }

  testWidgets('switching tabs shows the destination without a transition', (tester) async {
    await tester.pumpWidget(app());
    RootTabs.instance.select(RootTab.tickets);
    await tester.pump(); // zero-duration switch: a single frame is enough

    expect(find.text('page-tickets'), findsOneWidget);
    expect(find.text('page-home', skipOffstage: false), findsOneWidget, reason: 'an IndexedStack keeps the earlier tab mounted');
  });

  testWidgets('each destination is built once and keeps its state across switches', (tester) async {
    await tester.pumpWidget(app());
    for (final tab in [RootTab.tickets, RootTab.home, RootTab.tickets, RootTab.birthdays, RootTab.home]) {
      RootTabs.instance.select(tab);
      await tester.pump();
    }

    expect(counts[RootTab.home], 1);
    expect(counts[RootTab.tickets], 1, reason: 'a switch must not rebuild a visited destination');
    expect(counts[RootTab.birthdays], 1);
    expect(counts[RootTab.profile], isNull, reason: 'an unvisited destination is not built');
  });

  testWidgets('Back from an inner page returns to the same shell and tab', (tester) async {
    await tester.pumpWidget(app(initial: RootTab.birthdays));
    await tester.tap(find.byKey(const ValueKey('push-menu-birthdays')));
    await tester.pumpAndSettle();
    expect(find.text('inner-menu'), findsOneWidget);

    final navigator = Navigator.of(tester.element(find.text('inner-menu')));
    navigator.pop();
    await tester.pumpAndSettle();

    expect(find.text('page-birthdays'), findsOneWidget);
    expect(counts[RootTab.birthdays], 1, reason: 'returning from an inner page must not rebuild the tab');
  });

  testWidgets('opening a root destination from an inner page pops the inner page first', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byKey(const ValueKey('push-menu-home')));
    await tester.pumpAndSettle();
    expect(find.text('inner-menu'), findsOneWidget);

    // Route-level: from the inner page, a root destination pops back to the shell and selects it.
    final navigator = Navigator.of(tester.element(find.text('inner-menu')));
    openRootRoute(navigator, AppRoutes.profile);
    await tester.pumpAndSettle();

    expect(find.text('inner-menu'), findsNothing);
    expect(find.text('page-profile'), findsOneWidget);
    expect(RootTabs.instance.shellActive, isTrue);
  });
}
