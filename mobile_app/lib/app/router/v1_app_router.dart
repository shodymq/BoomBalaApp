import 'package:flutter/material.dart';

import '../../features/v1/data/v1_fixture_data_source.dart';
import '../../features/v1/presentation/pages/v1_birthday_request_page.dart';
import '../../features/v1/presentation/pages/v1_birthdays_page.dart';
import '../../features/v1/presentation/pages/v1_branch_details_page.dart';
import '../../features/v1/presentation/pages/v1_branch_selection_page.dart';
import '../../features/v1/presentation/pages/v1_home_page.dart';
import '../../features/v1/presentation/pages/v1_profile_page.dart';
import '../../features/v1/presentation/pages/v1_promotions_page.dart';
import '../../features/v1/presentation/pages/v1_navigation_arguments.dart';
import '../../features/v1/presentation/pages/v1_root_page.dart';
import 'app_routes.dart';

abstract final class V1AppRouter {
  static const _source = LocalV1FixtureDataSource();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final route = switch (settings.name) {
      AppRoutes.home => _root(
          current: 'home',
          child: const V1HomePage(source: _source),
          settings: settings,
        ),
      AppRoutes.birthdays => _root(
          current: 'birthdays',
          child: const V1BirthdaysPage(source: _source),
          settings: settings,
        ),
      AppRoutes.promotions || AppRoutes.promotionDetail => _root(
          current: 'promotions',
          child: const V1PromotionsPage(source: _source),
          settings: settings,
        ),
      AppRoutes.profile => _root(
          current: 'profile',
          child: const V1ProfilePage(source: _source),
          settings: settings,
        ),
      AppRoutes.branchSelection => _page(
          const V1BranchSelectionPage(source: _source),
          settings,
        ),
      AppRoutes.branchDetails => _page(
          V1BranchDetailsPage(
            branch: settings.arguments is V1BranchDetailsArguments
                ? (settings.arguments as V1BranchDetailsArguments).branch
                : null,
          ),
          settings,
        ),
      AppRoutes.requests => _page(
          V1BirthdayRequestPage(
            package: settings.arguments is V1BirthdayRequestArguments
                ? (settings.arguments as V1BirthdayRequestArguments).package
                : null,
          ),
          settings,
        ),
      _ => _root(
          current: 'home',
          child: const V1HomePage(source: _source),
          settings: const RouteSettings(name: AppRoutes.home),
        ),
    };
    return route;
  }

  static Route<dynamic> _root({
    required String current,
    required Widget child,
    required RouteSettings settings,
  }) {
    return _page(
      V1RootPage(current: current, child: child),
      settings,
    );
  }

  static Route<dynamic> _page(Widget page, RouteSettings settings) {
    return MaterialPageRoute<void>(
      builder: (_) => page,
      settings: settings,
    );
  }
}
