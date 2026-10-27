import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/app/router/v1_app_router.dart';
import 'package:star_kids_mobile/app/theme/app_theme.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/availability/data/api_availability_repository.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_repository.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/menu/domain/branch_menu.dart';
import 'package:star_kids_mobile/features/menu/domain/menu_repository.dart';
import 'package:star_kids_mobile/features/profile/domain/profile_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_repository.dart';
import 'package:star_kids_mobile/features/news/domain/news_item.dart';
import 'package:star_kids_mobile/features/news/domain/news_repository.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_repository.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/tickets/domain/ticket_config_repository.dart';
import 'package:star_kids_mobile/features/tickets/presentation/models/ticket_detail_page_args.dart';
import 'package:star_kids_mobile/features/v1/home/v1_home_loader.dart';
import 'package:star_kids_mobile/features/v1/presentation/info/v1_info_pages.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_birthday_request_page.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_home_page.dart';

// Regression tests for the dynamic home finalization: the selected branch, the booking copy, the ticket QR route, the
// refresh gesture and the read-only empty and error states.

class _Unused implements BranchRepository, NewsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _NoPackages implements BirthdayPackageRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _NoRequests implements BirthdayRequestRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _NoProfile implements ProfileRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Tickets implements IssuedTicketRepository {
  _Tickets(this.load);

  final Future<List<IssuedTicket>> Function() load;

  @override
  Future<List<IssuedTicket>> listIssuedTickets() => load();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Requests implements RequestHistoryRepository {
  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() async => const RequestHistoryFetchUnauthenticated();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Children implements ChildrenRepository {
  @override
  Future<Result<List<Child>>> fetchChildren() async => const Success(<Child>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _NewsHome implements NewsRepository {
  @override
  Future<List<NewsItem>> listPromotedNews({required int limit, required int offset}) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Promotions implements PromotionRepository {
  final requestedBranches = <String>[];

  @override
  Future<List<PromotionOffer>> listPromotions(String branchId) async {
    requestedBranches.add(branchId);
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// Records every branch id it is asked for, and fails the request so the page never goes on to load packages.
class _RecordingBranches implements BranchRepository {
  final requestedIds = <String>[];
  var listed = 0;

  @override
  Future<List<BranchOption>> listBranches() async {
    listed += 1;
    return const [];
  }

  @override
  Future<BranchOption> getBranch(String branchIdOrSlug) async {
    requestedIds.add(branchIdOrSlug);
    throw StateError('stop after the branch');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _NoTicketConfig implements TicketConfigRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Menu implements MenuRepository {
  _Menu({this.fail = false});

  final bool fail;
  final requestedBranches = <String>[];

  @override
  Future<BranchMenu> getForBranch(String branchId) async {
    requestedBranches.add(branchId);
    if (fail) throw StateError('menu is down');
    throw UnimplementedError('menu content is not needed here');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _NewsHistory implements NewsRepository {
  _NewsHistory(this.items, {this.fail = false});

  final List<NewsItem> items;
  final bool fail;

  @override
  Future<List<NewsItem>> listNotificationHistory({required int limit, required int offset}) async {
    if (fail) throw StateError('news is down');
    return items;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// Fails the first call, then answers: the retry button must really load again.
class _FlakyNews implements NewsRepository {
  var calls = 0;

  @override
  Future<List<NewsItem>> listNotificationHistory({required int limit, required int offset}) async {
    calls += 1;
    if (calls == 1) throw StateError('news is down');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

final _now = DateTime(2099, 5, 10);

IssuedTicket _ticket({String id = 't1'}) => IssuedTicket(
      ticketId: id,
      ticketNumber: 'B-1',
      ticketItemId: 'i1',
      title: 'Входной билет',
      branchId: 'b1',
      branchName: 'Главный',
      visitDate: _now,
      priceTenge: 3000,
      status: 'issued',
      issuedAt: DateTime(2099, 5, 1),
    );

V1HomeLoader _loader({
  required Future<List<IssuedTicket>> Function() tickets,
  _Promotions? promotions,
  String selectedBranchId = 'branch-chosen',
}) {
  return V1HomeLoader(
    tickets: _Tickets(tickets),
    requests: _Requests(),
    children: _Children(),
    news: _NewsHome(),
    promotions: promotions ?? _Promotions(),
    selectedBranchId: () => selectedBranchId,
  );
}

/// Same theme wrapping as the app. Every pushed route is recorded with its arguments and lands on a plain screen.
Widget _app(Widget home, {List<RouteSettings>? pushed}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    locale: const Locale('ru'),
    supportedLocales: const [Locale('ru'), Locale('kk')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) => SKTheme(
      dark: false,
      colors: SKColorScheme.light(),
      child: child!,
    ),
    onGenerateRoute: (settings) {
      pushed?.add(settings);
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => Scaffold(body: Text('screen ${settings.name}')),
      );
    },
    home: home,
  );
}

Future<void> _pump(WidgetTester tester, Widget app) {
  // Tall enough that the whole home is built: ListView builds only what is near the screen.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(app);
}

// The refresh spinner is a private Material type; match it by name inside the RefreshIndicator.
Finder _spinner() => find.descendant(
      of: find.byType(RefreshIndicator),
      matching: find.byWidgetPredicate((w) => w.runtimeType.toString().contains('RefreshProgressIndicator')),
    );

void main() {
  group('offers belong to the branch the parent selected', () {
    testWidgets('promotions are loaded for the selected branch, never for the first branch in a list', (tester) async {
      final promotions = _Promotions();
      await _pump(tester, _app(V1HomePage(
        loader: _loader(
          tickets: () async => const [],
          promotions: promotions,
          selectedBranchId: 'branch-chosen',
        ),
        now: () => _now,
      )));
      await tester.pumpAndSettle();

      expect(promotions.requestedBranches, ['branch-chosen']);
    });

    testWidgets('with no selected branch the home asks for no promotions', (tester) async {
      final promotions = _Promotions();
      await _pump(tester, _app(V1HomePage(
        loader: _loader(
          tickets: () async => const [],
          promotions: promotions,
          selectedBranchId: '',
        ),
        now: () => _now,
      )));
      await tester.pumpAndSettle();

      expect(promotions.requestedBranches, isEmpty);
      expect(find.text('Сейчас новых предложений нет.'), findsOneWidget);
    });

    testWidgets('the birthday request goes to the selected branch, and the list is never used to pick one', (tester) async {
      final branches = _RecordingBranches();
      final deps = V1RequestDeps(
        branches: branches,
        packages: _NoPackages(),
        children: _Children(),
        requests: _NoRequests(),
        profile: _NoProfile(),
        availability: ApiAvailabilityRepository(apiClient: ApiClient(baseUrl: 'http://127.0.0.1:1/api/v1')),
        selectedBranchId: () => 'branch-chosen',
      );
      await _pump(tester, _app(V1BirthdayRequestPage(deps: deps, today: _now)));
      await tester.pumpAndSettle();

      expect(branches.requestedIds, ['branch-chosen']);
      expect(branches.listed, 0);
    });
  });

  group('a valid ticket opens its working QR view', () {
    testWidgets('"Показать QR" opens the ticket detail with that ticket id', (tester) async {
      final pushed = <RouteSettings>[];
      await _pump(tester, _app(V1HomePage(
        loader: _loader(tickets: () async => [_ticket(id: 'ticket-42')]),
        now: () => _now,
      ), pushed: pushed));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Показать QR'));
      await tester.pumpAndSettle();

      expect(pushed.single.name, AppRoutes.ticketDetail);
      expect(pushed.single.arguments, isA<TicketDetailPageArgs>());
      expect((pushed.single.arguments as TicketDetailPageArgs).ticketId, 'ticket-42');
    });

    test('the ticket route is a real screen: its name is kept, it is not the home fallback', () {
      final route = V1AppRouter.onGenerateRoute(const RouteSettings(
        name: AppRoutes.ticketDetail,
        arguments: TicketDetailPageArgs(ticketId: 'ticket-42'),
      ));
      expect(route.settings.name, AppRoutes.ticketDetail);
      expect(route.settings.arguments, isA<TicketDetailPageArgs>());
    });
  });

  group('pull to refresh waits for the real load', () {
    testWidgets('the spinner stays until the reload finishes, and the content stays on screen meanwhile', (tester) async {
      final gate = Completer<List<IssuedTicket>>();
      var calls = 0;
      await _pump(tester, _app(V1HomePage(
        loader: _loader(tickets: () {
          calls += 1;
          return calls == 1 ? Future.value([_ticket()]) : gate.future;
        }),
        now: () => _now,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Ваш билет'), findsOneWidget);

      tester.state<RefreshIndicatorState>(find.byType(RefreshIndicator)).show();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 2, reason: 'the refresh started a second load');

      expect(_spinner(), findsOneWidget, reason: 'spinner must wait for the load');
      expect(find.text('Ваш билет'), findsOneWidget, reason: 'the last answer stays under the spinner');

      gate.complete([]);
      await tester.pumpAndSettle();

      expect(_spinner(), findsNothing);
      expect(find.text('Ваш билет'), findsNothing);
      expect(find.text('Добро пожаловать в Boom Bala'), findsOneWidget, reason: 'the reload is shown, not the old answer');
    });
  });

  group('read-only screens: empty and error are different', () {
    testWidgets('a menu with no branch selected is "not published", never an error', (tester) async {
      await _pump(tester, _app(V1MenuPage(
        menu: _Menu(),
        branches: _Unused(),
        selectedBranchId: () => '',
      )));
      await tester.pumpAndSettle();

      expect(find.text('Меню пока не опубликовано. Уточните в центре.'), findsOneWidget);
      expect(find.text('Не удалось загрузить данные. Проверьте связь.'), findsNothing);
    });

    testWidgets('a menu that fails to load shows an error with retry, not the empty message', (tester) async {
      final menu = _Menu(fail: true);
      await _pump(tester, _app(V1MenuPage(
        menu: menu,
        branches: _Unused(),
        selectedBranchId: () => 'branch-chosen',
      )));
      await tester.pumpAndSettle();

      expect(find.text('Не удалось загрузить данные. Проверьте связь.'), findsOneWidget);
      expect(find.text('Повторить'), findsOneWidget);
      expect(find.text('Меню пока не опубликовано. Уточните в центре.'), findsNothing);
      expect(menu.requestedBranches, ['branch-chosen']);
    });

    testWidgets('notifications with no history say so, in their own words', (tester) async {
      await _pump(tester, _app(V1NotificationsPage(news: _NewsHistory(const []))));
      await tester.pumpAndSettle();

      expect(find.text('Уведомлений пока нет.'), findsOneWidget);
    });

    testWidgets('notifications that fail to load show an error, not an empty history', (tester) async {
      await _pump(tester, _app(V1NotificationsPage(news: _NewsHistory(const [], fail: true))));
      await tester.pumpAndSettle();

      expect(find.text('Не удалось загрузить данные. Проверьте связь.'), findsOneWidget);
      expect(find.text('Уведомлений пока нет.'), findsNothing);
    });

    testWidgets('"Повторить" really loads again and shows the answer', (tester) async {
      final news = _FlakyNews();
      await _pump(tester, _app(V1NotificationsPage(news: news)));
      await tester.pumpAndSettle();
      expect(find.text('Повторить'), findsOneWidget);

      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();

      expect(news.calls, 2);
      expect(find.text('Уведомлений пока нет.'), findsOneWidget);
      expect(find.text('Повторить'), findsNothing);
    });

    testWidgets('tickets with no branch selected show "prices at the centre", not a failure', (tester) async {
      await _pump(tester, _app(V1TicketsPage(
        tickets: _Tickets(() async => const []),
        ticketConfig: _NoTicketConfig(),
        branches: _Unused(),
        selectedBranchId: () => '',
      )));
      await tester.pumpAndSettle();

      expect(find.text('Цены уточните в центре.'), findsOneWidget);
      expect(find.text('Действующих билетов нет.'), findsOneWidget);
    });

    testWidgets('a valid ticket in the list opens its QR; an expired one does not', (tester) async {
      final pushed = <RouteSettings>[];
      final expired = IssuedTicket(
        ticketId: 'old',
        ticketNumber: 'B-0',
        ticketItemId: 'i0',
        title: 'Старый билет',
        branchId: 'b1',
        branchName: 'Главный',
        visitDate: DateTime(2000, 1, 1),
        priceTenge: 3000,
        status: 'redeemed',
        issuedAt: DateTime(1999, 12, 1),
      );
      await _pump(tester, _app(V1TicketsPage(
        tickets: _Tickets(() async => [_ticket(id: 'live'), expired]),
        ticketConfig: _NoTicketConfig(),
        branches: _Unused(),
        selectedBranchId: () => '',
      ), pushed: pushed));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Старый билет'));
      await tester.pumpAndSettle();
      expect(pushed, isEmpty, reason: 'an expired ticket has no QR to open');

      await tester.tap(find.text('Входной билет'));
      await tester.pumpAndSettle();
      expect((pushed.single.arguments as TicketDetailPageArgs).ticketId, 'live');
    });
  });
}
