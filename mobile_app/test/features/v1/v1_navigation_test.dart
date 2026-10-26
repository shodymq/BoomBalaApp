import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/app/router/v1_app_router.dart';
import 'package:star_kids_mobile/app/widgets/v1_root_navigation.dart';

import '../../helpers/test_app_harness.dart';

void main() {
  testWidgets('V1 navigation has four tabs and no payment entry points', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildTestApp(
        child: const V1RootNavigation(
          current: 'home',
          child: Scaffold(body: Text('V1 home')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Главная'), findsOneWidget);
    expect(find.text('Праздники'), findsOneWidget);
    expect(find.text('Акции'), findsOneWidget);
    expect(find.text('Профиль'), findsOneWidget);
    expect(find.text('Билеты'), findsNothing);
    expect(find.text('QR'), findsNothing);
    expect(find.text('Бонусы'), findsNothing);
    expect(find.text('Купить входной билет'), findsNothing);
  });

  testWidgets('V1 navigation reports the selected tab', (tester) async {
    String? selected;
    await tester.pumpWidget(
      buildTestApp(
        child: V1RootNavigation(
          current: 'home',
          onNavigate: (value) => selected = value,
          child: const Scaffold(body: Text('V1 home')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Акции'));
    expect(selected, 'promotions');
  });

  test('V1 redirects payment and legacy routes to home', () {
    for (final routeName in [
      AppRoutes.ticketDetail,
      AppRoutes.payments,
      AppRoutes.loyalty,
      AppRoutes.checkout,
      AppRoutes.customerQr,
    ]) {
      final route = V1AppRouter.onGenerateRoute(
        RouteSettings(name: routeName),
      );
      expect(route.settings.name, AppRoutes.home);
    }
  });

  test('V1 opens its read-only information screens for tickets, passes, menu and notifications', () {
    for (final routeName in [
      AppRoutes.tickets,
      AppRoutes.passes,
      AppRoutes.menu,
      AppRoutes.notifications,
    ]) {
      final route = V1AppRouter.onGenerateRoute(
        RouteSettings(name: routeName),
      );
      expect(route.settings.name, routeName);
    }
  });
}
