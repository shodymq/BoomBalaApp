import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_router.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';

void main() {
  group('bottom-bar destinations switch without a transition', () {
    for (final name in [
      AppRoutes.home,
      AppRoutes.tickets,
      AppRoutes.birthdays,
      AppRoutes.profile,
    ]) {
      test('$name has a zero-duration route', () {
        final route = AppRouter.onGenerateRoute(RouteSettings(name: name));
        expect(route, isA<PageRouteBuilder<dynamic>>());
        expect((route as PageRouteBuilder<dynamic>).transitionDuration, Duration.zero);
        expect(route.reverseTransitionDuration, Duration.zero);
      });
    }

    test('inner pages keep the Cupertino transition', () {
      final route = AppRouter.onGenerateRoute(const RouteSettings(name: AppRoutes.menu));
      expect(route, isA<CupertinoPageRoute<dynamic>>());
    });
  });
}
