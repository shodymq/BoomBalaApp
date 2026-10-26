import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/router/app_routes.dart';
import 'package:star_kids_mobile/app/router/v1_app_router.dart';
import 'package:star_kids_mobile/app/theme/app_theme.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_option.dart';
import 'package:star_kids_mobile/features/branches/domain/branch_repository.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/children/domain/children_repository.dart';
import 'package:star_kids_mobile/features/news/domain/news_item.dart';
import 'package:star_kids_mobile/features/news/domain/news_repository.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_offer.dart';
import 'package:star_kids_mobile/features/promotions/domain/promotion_repository.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_item.dart';
import 'package:star_kids_mobile/features/request_history/domain/request_history_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/request_status.dart';
import 'package:star_kids_mobile/features/requests/domain/request_type.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket.dart';
import 'package:star_kids_mobile/features/tickets/domain/issued_ticket_repository.dart';
import 'package:star_kids_mobile/features/v1/home/v1_home_loader.dart';
import 'package:star_kids_mobile/features/v1/presentation/pages/v1_home_page.dart';

// Repository fakes. Only the methods the home loader calls are implemented; anything else throws.
class _Tickets implements IssuedTicketRepository {
  _Tickets(this.load);

  final Future<List<IssuedTicket>> Function() load;

  @override
  Future<List<IssuedTicket>> listIssuedTickets() => load();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Requests implements RequestHistoryRepository {
  _Requests(this.load);

  final Future<RequestHistoryFetchResult> Function() load;

  @override
  Future<RequestHistoryFetchResult> fetchMyRequests() => load();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Children implements ChildrenRepository {
  _Children(this.load);

  final Future<Result<List<Child>>> Function() load;

  @override
  Future<Result<List<Child>>> fetchChildren() => load();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _News implements NewsRepository {
  _News(this.load);

  final Future<List<NewsItem>> Function() load;

  @override
  Future<List<NewsItem>> listPromotedNews({required int limit, required int offset}) => load();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Branches implements BranchRepository {
  _Branches(this.load);

  final Future<List<BranchOption>> Function() load;

  @override
  Future<List<BranchOption>> listBranches() => load();

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

class _Promotions implements PromotionRepository {
  @override
  Future<List<PromotionOffer>> listPromotions(String branchId) async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

final _now = DateTime(2099, 5, 10);

IssuedTicket _ticket({String title = 'Входной билет', DateTime? visit}) => IssuedTicket(
      ticketId: 't1',
      ticketNumber: 'B-1',
      ticketItemId: 'i1',
      title: title,
      branchId: 'b1',
      branchName: 'Главный',
      visitDate: visit ?? _now,
      priceTenge: 3000,
      status: 'issued',
      issuedAt: DateTime(2099, 5, 1),
    );

RequestHistoryItem _booking({RequestStatus status = RequestStatus.booked, DateTime? date}) => RequestHistoryItem(
      id: 'r1',
      type: RequestType.birthdayRequest,
      status: status,
      createdAt: DateTime(2099, 5, 2),
      requestedDate: date ?? DateTime(2099, 6, 1),
      childName: 'Тест-ребёнок',
    );

Future<T> _never<T>() => Completer<T>().future;

/// The real home page with the real loader; each repository is a fake. Defaults are the empty family.
V1HomeLoader _loader({
  Future<List<IssuedTicket>> Function()? tickets,
  Future<RequestHistoryFetchResult> Function()? requests,
  Future<Result<List<Child>>> Function()? children,
  Future<List<NewsItem>> Function()? news,
}) {
  return V1HomeLoader(
    tickets: _Tickets(tickets ?? () async => const []),
    requests: _Requests(requests ?? () async => const RequestHistoryFetchUnauthenticated()),
    children: _Children(children ?? () async => const Success(<Child>[])),
    news: _News(news ?? () async => const []),
    branches: _Branches(() async => const []),
    promotions: _Promotions(),
  );
}

/// Same theme wrapping as the app; every navigation is recorded in [pushed] and lands on a plain screen.
Widget _app(Widget home, {List<String>? pushed}) {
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
      pushed?.add(settings.name ?? '');
      return MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => Scaffold(body: Text('screen ${settings.name}')),
      );
    },
    home: home,
  );
}

Widget _home(V1HomeLoader loader) => V1HomePage(loader: loader, now: () => _now);

// Tall enough that the whole home is built: ListView builds only what is near the screen.
Future<void> _pump(WidgetTester tester, Widget app) {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(app);
}

void main() {
  setUp(() {
    // The release fixture gate is closed in tests too: no demo data can reach the home.
    expect(AppEnvironment.demoDataCompiledIn, isFalse);
  });

  group('hero follows the family data', () {
    testWidgets('a new client with no data sees the welcome, not invented tickets or bookings', (tester) async {
      await _pump(tester, _app(_home(_loader())));
      await tester.pumpAndSettle();

      expect(find.text('Добро пожаловать в Boom Bala'), findsOneWidget);
      expect(find.text('Выбрать филиал'), findsOneWidget);
      expect(find.text('Ваш билет'), findsNothing);
      expect(find.text('Праздник подтверждён'), findsNothing);
      expect(find.text('Заявка на праздник'), findsNothing);
      expect(find.text('Сейчас новых предложений нет.'), findsOneWidget);
      expect(find.text('Добавьте ребёнка, чтобы видеть его праздники.'), findsOneWidget);
    });

    testWidgets('a valid ticket is the first hero, ahead of a confirmed booking', (tester) async {
      await _pump(tester, _app(_home(_loader(
        tickets: () async => [_ticket(title: 'Входной билет')],
        requests: () async => RequestHistoryFetchSuccess(items: [_booking()], total: 1),
      ))));
      await tester.pumpAndSettle();

      expect(find.text('Ваш билет'), findsOneWidget);
      expect(find.text('Открыть билеты'), findsOneWidget);
      expect(find.text('Праздник подтверждён'), findsNothing);
    });

    testWidgets('a confirmed booking shows its own hero', (tester) async {
      await _pump(tester, _app(_home(_loader(
        requests: () async => RequestHistoryFetchSuccess(items: [_booking()], total: 1),
      ))));
      await tester.pumpAndSettle();

      expect(find.text('Праздник подтверждён'), findsOneWidget);
      expect(find.text('Выбрать другой день'), findsOneWidget);
      expect(find.text('Ваш билет'), findsNothing);
    });

    testWidgets('a failed tickets block does not hide the confirmed booking', (tester) async {
      await _pump(tester, _app(_home(_loader(
        tickets: () => Future.error(StateError('network')),
        requests: () async => RequestHistoryFetchSuccess(items: [_booking()], total: 1),
      ))));
      await tester.pumpAndSettle();

      expect(find.text('Праздник подтверждён'), findsOneWidget);
      expect(find.text('Ваш билет'), findsNothing);
      expect(find.text('Что запланируем?'), findsNothing);
    });

    testWidgets('a failed requests block gives the services hero, never the welcome as if the family were empty', (tester) async {
      await _pump(tester, _app(_home(_loader(
        requests: () => Future.error(StateError('timeout')),
      ))));
      await tester.pumpAndSettle();

      expect(find.text('Что запланируем?'), findsOneWidget);
      expect(find.text('Добро пожаловать в Boom Bala'), findsNothing);
    });

    testWidgets('while the blocks load the home shows the loading state', (tester) async {
      await _pump(tester, _app(_home(_loader(tickets: _never))));
      await tester.pump();

      expect(find.text('Загружаем главную…'), findsOneWidget);
      expect(find.text('Добро пожаловать в Boom Bala'), findsNothing);
    });

    testWidgets('promoted news shows as an offer with its badge', (tester) async {
      await _pump(tester, _app(_home(_loader(
        news: () async => [
          NewsItem(id: 'n1', title: 'Новость недели', imageUrl: '', createdAt: DateTime(2099, 5, 1)),
        ],
      ))));
      await tester.pumpAndSettle();

      expect(find.text('Новость недели'), findsOneWidget);
      expect(find.text('Новость'), findsOneWidget);
    });
  });

  group('navigation', () {
    const tiles = {
      'Билеты и цены': AppRoutes.tickets,
      'Дни рождения': AppRoutes.birthdays,
      'Абонементы': AppRoutes.passes,
      'Меню кафе': AppRoutes.menu,
      'Акции': AppRoutes.promotions,
      'Филиалы': AppRoutes.branchSelection,
    };

    for (final entry in tiles.entries) {
      testWidgets('quick action "${entry.key}" opens ${entry.value}', (tester) async {
        final pushed = <String>[];
        await _pump(tester, _app(_home(_loader()), pushed: pushed));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text(entry.key));
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();

        expect(pushed, contains(entry.value));
      });
    }

    testWidgets('the welcome hero leads to branch selection', (tester) async {
      final pushed = <String>[];
      await _pump(tester, _app(_home(_loader()), pushed: pushed));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Выбрать филиал'));
      await tester.pumpAndSettle();

      expect(pushed, contains(AppRoutes.branchSelection));
    });

    testWidgets('every quick action and hero route is a real V1 screen, not the home fallback', (tester) async {
      final routes = [
        ...tiles.values,
        AppRoutes.notifications,
        AppRoutes.profile,
      ];
      for (final route in routes) {
        final resolved = V1AppRouter.onGenerateRoute(RouteSettings(name: route));
        expect(resolved.settings.name, route, reason: 'route $route falls back to home');
      }
    });

    testWidgets('quick actions and bell/profile icons carry screen-reader labels', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _app(_home(_loader())));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Билеты и цены')),
        matchesSemantics(isButton: true, hasTapAction: true, label: 'Билеты и цены'),
      );
      expect(find.byTooltip('Уведомления'), findsOneWidget);
      expect(find.byTooltip('Профиль'), findsOneWidget);
      handle.dispose();
    });
  });

  group('release safety on the home', () {
    // Strings that exist only in the demo fixtures. None may reach any home state.
    const fixtureStrings = [
      'Семья Boom Bala',
      '+7 700 000 00 00',
      'Филиал пока не выбран',
      'Алина',
      'MAGIC PARTY',
      'WOW PARTY',
      'STAR PARTY',
      'Boom Bala Al-Farabi',
      'Выходные в Boom Bala',
      'Повод вернуться всей семьей в выходные',
    ];
    // Online payment and loyalty entry points. Payments are off in V1: no CTA may say these.
    const paymentWords = ['Оплат', 'оплат', 'Купить', 'Kaspi', 'Бонус', 'QR', 'Checkout'];

    String visibleText(WidgetTester tester) => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
        .join('\n');

    final states = <String, V1HomeLoader Function()>{
      'new client': () => _loader(),
      'valid ticket': () => _loader(tickets: () async => [_ticket()]),
      'confirmed booking': () => _loader(
            requests: () async => RequestHistoryFetchSuccess(items: [_booking()], total: 1),
          ),
      'failed blocks': () => _loader(
            tickets: () => Future.error(StateError('x')),
            requests: () => Future.error(StateError('y')),
            news: () => Future.error(StateError('z')),
          ),
    };

    for (final state in states.entries) {
      testWidgets('"${state.key}" shows no payment CTA and no fixture data', (tester) async {
        await _pump(tester, _app(_home(state.value())));
        await tester.pumpAndSettle();
        final text = visibleText(tester);

        for (final s in fixtureStrings) {
          expect(text.contains(s), isFalse, reason: 'fixture string "$s" on the home');
        }
        for (final w in paymentWords) {
          expect(text.contains(w), isFalse, reason: 'payment word "$w" on the home');
        }
      });
    }
  });

  group('layout and text', () {
    testWidgets('a 320 px screen with long Russian and Kazakh text does not overflow', (tester) async {
      tester.view.physicalSize = const Size(640, 1400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const long = 'Очень длинное название входного билета для проверки переноса строк. '
          'Бұл — қазақ тіліндегі өте ұзын атау, экранға сыймайтын мәтінді тексеру үшін.';
      await tester.pumpWidget(_app(_home(_loader(
        tickets: () async => [_ticket(title: long * 3)],
        requests: () async => RequestHistoryFetchSuccess(items: [_booking()], total: 1),
      ))));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Ваш билет'), findsOneWidget);
    });
  });
}
