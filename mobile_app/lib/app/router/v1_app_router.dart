import 'package:flutter/material.dart';

import '../../features/v1/data/v1_data_source.dart';
import 'v1_data_source_resolver.dart';
import '../../features/v1/home/v1_home_loader.dart';
import '../di/service_registry.dart';
import '../../features/v1/presentation/pages/v1_birthday_request_page.dart';
import '../../features/v1/presentation/pages/v1_birthdays_page.dart';
import '../../features/v1/presentation/pages/v1_branch_details_page.dart';
import '../../features/v1/presentation/pages/v1_branch_selection_page.dart';
import '../../features/v1/presentation/pages/v1_home_page.dart';
import '../../features/v1/presentation/info/v1_info_pages.dart';
import '../../features/v1/presentation/pages/v1_profile_page.dart';
import '../../features/v1/presentation/pages/v1_promotions_page.dart';
import '../../features/v1/presentation/pages/v1_navigation_arguments.dart';
import '../../features/v1/presentation/pages/v1_root_page.dart';
import 'app_routes.dart';

abstract final class V1AppRouter {
  static final V1DataSource _source = resolveV1DataSource();
  static final V1RequestDeps _requestDeps = resolveV1RequestDeps();
  static final V1HomeLoader _homeLoader = resolveV1HomeLoader();

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final route = switch (settings.name) {
      AppRoutes.home => _root(
          current: 'home',
          child: V1HomePage(loader: _homeLoader),
          settings: settings,
        ),
      AppRoutes.tickets => _page(
          V1TicketsPage(
            tickets: ServiceRegistry.issuedTicketRepository,
            ticketConfig: ServiceRegistry.ticketConfigRepository,
            branches: ServiceRegistry.branchRepository,
          ),
          settings,
        ),
      AppRoutes.passes => _page(
          V1PassesPage(passes: ServiceRegistry.passRepository),
          settings,
        ),
      AppRoutes.menu => _page(
          V1MenuPage(
            menu: ServiceRegistry.menuRepository,
            branches: ServiceRegistry.branchRepository,
          ),
          settings,
        ),
      AppRoutes.notifications => _page(
          V1NotificationsPage(news: ServiceRegistry.newsRepository),
          settings,
        ),
      AppRoutes.birthdays => _root(
          current: 'birthdays',
          child: V1BirthdaysPage(source: _source),
          settings: settings,
        ),
      AppRoutes.promotions || AppRoutes.promotionDetail => _root(
          current: 'promotions',
          child: V1PromotionsPage(source: _source),
          settings: settings,
        ),
      AppRoutes.profile => _root(
          current: 'profile',
          child: V1ProfilePage(source: _source),
          settings: settings,
        ),
      AppRoutes.branchSelection => _page(
          V1BranchSelectionPage(source: _source),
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
            deps: _requestDeps,
            initialPackage: settings.arguments is V1BirthdayRequestArguments
                ? (settings.arguments as V1BirthdayRequestArguments).package
                : null,
          ),
          settings,
        ),
      _ => _root(
          current: 'home',
          child: V1HomePage(loader: _homeLoader),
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
