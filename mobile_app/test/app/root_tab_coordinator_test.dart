import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/app/widgets/star_kids_root_navigation.dart';
import 'package:star_kids_mobile/core/design_system/widgets/star_kids_motion.dart';

class _Obs extends NavigatorObserver {
  final List<Route<dynamic>> stack = [];
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
    stack.add(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = stack.indexOf(oldRoute!);
    if (i >= 0) stack[i] = newRoute!;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      stack.remove(route);
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      stack.remove(route);
}

void main() {
  testWidgets('rapid tab taps: last intent wins, stack never grows',
      (tester) async {
    RootTabCoordinator.reset();
    final obs = _Obs();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      navigatorObservers: [obs],
      initialRoute: AppRoutes.home,
      onGenerateRoute: (s) => buildBBTabRoute<dynamic>(
        settings: s,
        page: Scaffold(body: Text('page:${s.name}')),
      ),
    ));
    await tester.pumpAndSettle();
    final nav = key.currentState!;
    RootTabCoordinator.syncCurrent('home');
    final depthAtStart = obs.stack.length;

    RootTabCoordinator.request(nav, 'tickets');
    await tester.pump(const Duration(milliseconds: 30));
    RootTabCoordinator.request(nav, 'birthdays');
    await tester.pump(const Duration(milliseconds: 30));
    RootTabCoordinator.request(nav, 'profile');
    await tester.pump(const Duration(milliseconds: 30));
    RootTabCoordinator.request(nav, 'birthdays'); // last intent
    await tester.pumpAndSettle();

    expect(find.text('page:${AppRoutes.birthdays}'), findsOneWidget);
    expect(find.textContaining('page:'), findsOneWidget);
    // Replacements only: the stack is exactly as deep as before.
    expect(obs.stack.length, depthAtStart);
  });

  testWidgets('asking for the current tab while busy clears the queue',
      (tester) async {
    RootTabCoordinator.reset();
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: key,
      initialRoute: AppRoutes.home,
      onGenerateRoute: (s) => buildBBTabRoute<dynamic>(
        settings: s,
        page: Scaffold(body: Text('page:${s.name}')),
      ),
    ));
    await tester.pumpAndSettle();
    RootTabCoordinator.syncCurrent('home');
    RootTabCoordinator.request(key.currentState!, 'tickets');
    RootTabCoordinator.request(key.currentState!, 'profile');
    RootTabCoordinator.request(key.currentState!, 'tickets');
    await tester.pumpAndSettle();
    expect(find.text('page:${AppRoutes.tickets}'), findsOneWidget);
  });
}
