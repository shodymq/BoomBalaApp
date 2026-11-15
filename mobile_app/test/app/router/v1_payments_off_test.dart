import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/app/router/v1_app_router.dart';
import 'package:star_kids_mobile/features/passes/presentation/pages/pass_detail_page.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/ticket_detail_page.dart';
import 'package:star_kids_mobile/features/tickets/presentation/pages/tickets_page.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_root_page.dart';

import 'package:star_kids_mobile/app/theme/app_theme.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';

/// V1 has no online payments. The payment screens stay in the code (dormant, see roadmap N09), but no route
/// opens them in V1: every payment route falls back to the V1 home.
/// Lets pending timers of the screens run out, then disposes the tree (flutter_test requires no pending timers).
Future<void> _dispose(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 20));
  await tester.pumpWidget(const SizedBox());
}

void main() {
  // Routes that must never reach a payment: they fall back to the V1 home. Tickets and passes have read-only V1 screens
  // (checked separately below). The ticket QR route is a V1 screen with no purchase on it (v1_home_regressions_test).
  const paymentRoutes = [
    AppRoutes.payments,
    AppRoutes.checkout,
  ];

  for (final route in paymentRoutes) {
    testWidgets('V1 route $route opens no payment screen', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          onGenerateRoute: V1AppRouter.onGenerateRoute,
          initialRoute: route,
          builder: (context, appChild) => SKTheme(
            dark: false,
            colors: SKColorScheme.light(),
            child: appChild!,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TicketsPage), findsNothing);
      expect(find.byType(TicketDetailPage), findsNothing);
      expect(find.byType(PassDetailPage), findsNothing);
      expect(find.byType(V1RootPage), findsOneWidget);
      await _dispose(tester);
    });
  }

  for (final route in [AppRoutes.tickets, AppRoutes.passes]) {
    testWidgets('V1 route $route opens a read-only screen, not a purchase screen', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          onGenerateRoute: V1AppRouter.onGenerateRoute,
          initialRoute: route,
          builder: (context, appChild) => SKTheme(
            dark: false,
            colors: SKColorScheme.light(),
            child: appChild!,
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(TicketsPage), findsNothing);
      expect(find.byType(PassDetailPage), findsNothing);
      expect(find.text('Купить'), findsNothing);
      expect(find.text('Оплатить'), findsNothing);
      expect(find.text('Перейти к оплате'), findsNothing);
      await _dispose(tester);
    });
  }
}
