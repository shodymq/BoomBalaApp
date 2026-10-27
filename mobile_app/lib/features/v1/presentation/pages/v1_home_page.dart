import 'package:flutter/material.dart';

import '../../../../app/router/app_routes.dart';
import '../../../../core/design_system/widgets/sk_card.dart';
import '../../../../core/design_system/widgets/star_kids_brand_logo.dart';
import '../../../children/domain/child.dart';
import '../../../news/domain/news_item.dart';
import '../../../promotions/domain/promotion_offer.dart';
import '../../../request_history/domain/request_history_item.dart';
import '../../../tickets/presentation/models/ticket_detail_page_args.dart';
import '../../home/v1_home_loader.dart';
import '../../home/v1_home_model.dart';
import '../widgets/v1_state_view.dart';
import 'v1_page_scaffold.dart';

/// The home of the parent app. What it shows depends on the family's real data (see choosePriority); each block loads and
/// fails on its own. No balance, no invented ticket, child, booking or event is ever shown.
class V1HomePage extends StatefulWidget {
  const V1HomePage({super.key, required this.loader, this.now});

  final V1HomeLoader loader;

  /// Overridable for tests.
  final DateTime Function()? now;

  @override
  State<V1HomePage> createState() => _V1HomePageState();
}

class _V1HomePageState extends State<V1HomePage> {
  late Future<V1HomeSnapshot> _future;

  /// The last answer. It stays on screen while a refresh runs, so the content does not blank under the spinner.
  V1HomeSnapshot? _last;

  @override
  void initState() {
    super.initState();
    _future = widget.loader.load();
  }

  DateTime get _today {
    final n = widget.now?.call() ?? DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// Starts a load and completes only when it has finished. The pull-to-refresh spinner waits for this future.
  Future<void> _reload() async {
    final next = widget.loader.load();
    setState(() {
      _future = next;
    });
    try {
      _last = await next;
    } catch (_) {
      // The error is shown by the builder; the refresh gesture itself just ends.
    }
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Boom Bala',
      body: FutureBuilder<V1HomeSnapshot>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return V1StateView.error(
              error: 'Не удалось открыть главную. Проверьте связь.',
              onRetry: () => setState(() {
                _future = widget.loader.load();
              }),
            );
          }
          final data = snapshot.data ?? _last;
          if (data == null) {
            return const V1StateView.loading(message: 'Загружаем главную…');
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: _HomeContent(snapshot: data, today: _today),
          );
        },
      ),
    );
  }
}

class _HomeContent extends StatelessWidget {
  const _HomeContent({required this.snapshot, required this.today});

  final V1HomeSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final plan = choosePriority(snapshot, today: today);
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Row(
          children: [
            const StarKidsBrandLogo(logoSize: 44),
            const SizedBox(width: 12),
            Expanded(child: Text('Boom Bala', style: theme.textTheme.titleLarge)),
            IconButton(
              tooltip: 'Уведомления',
              icon: const Icon(Icons.notifications_none_rounded),
              onPressed: () => Navigator.of(context).pushNamed(AppRoutes.notifications),
            ),
            IconButton(
              tooltip: 'Профиль',
              icon: const Icon(Icons.person_outline_rounded),
              onPressed: () => Navigator.of(context).pushNamed(AppRoutes.profile),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Hero(plan: plan),
        const SizedBox(height: 24),
        const _QuickActions(),
        const SizedBox(height: 24),
        _Offers(snapshot: snapshot),
        const SizedBox(height: 24),
        _Family(snapshot: snapshot, today: today),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.plan});

  final V1HeroPlan plan;

  @override
  Widget build(BuildContext context) {
    switch (plan.kind) {
      case V1HeroKind.validTicket:
        final t = plan.ticket!;
        return _HeroCard(
          title: 'Ваш билет',
          body: [
            t.title,
            if (t.visitDate != null) 'Дата: ${_fmt(t.visitDate!)}',
          ].join('\n'),
          action: 'Показать QR',
          route: AppRoutes.ticketDetail,
          arguments: TicketDetailPageArgs(ticketId: t.ticketId),
        );
      case V1HeroKind.bookingRequest:
        // The status is the one the centre set. The app does not say "confirmed": the parent API has no reservation.
        final r = plan.request!;
        return _HeroCard(
          title: 'Заявка на праздник',
          body: _bookingLines(r).join('\n'),
          action: 'Календарь праздников',
          route: AppRoutes.birthdays,
        );
      case V1HeroKind.services:
        return const _HeroCard(
          title: 'Что запланируем?',
          body: 'Праздник, абонемент или визит с семьёй. Выберите филиал и посмотрите услуги.',
          action: 'Запланировать праздник',
          route: AppRoutes.birthdays,
        );
      case V1HeroKind.newClient:
        return const _HeroCard(
          title: 'Добро пожаловать в Boom Bala',
          body: 'Выберите филиал и посмотрите праздники, билеты и меню.',
          action: 'Выбрать филиал',
          route: AppRoutes.branchSelection,
          secondary: 'Праздники',
          secondaryRoute: AppRoutes.birthdays,
        );
    }
  }
}

List<String> _bookingLines(RequestHistoryItem b) => [
      b.status.userFacingLabel,
      // The day the parent asked for. It is not a confirmed booking date.
      if (b.requestedDate != null) 'Желаемая дата: ${_fmt(b.requestedDate!)}',
      if (b.package != null) b.package!.name,
      if (b.childName != null && b.childName!.isNotEmpty) b.childName!,
      if (b.branch != null) b.branch!.name,
    ];

String _fmt(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.title,
    required this.body,
    required this.action,
    required this.route,
    this.arguments,
    this.secondary,
    this.secondaryRoute,
  });

  final String title;
  final String body;
  final String action;
  final String route;
  final Object? arguments;
  final String? secondary;
  final String? secondaryRoute;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(body),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () => Navigator.of(context).pushNamed(route, arguments: arguments),
                child: Text(action),
              ),
              if (secondary != null && secondaryRoute != null)
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pushNamed(secondaryRoute!),
                  child: Text(secondary!),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    const tiles = [
      (label: 'Билеты и цены', icon: Icons.confirmation_number_outlined, route: AppRoutes.tickets),
      (label: 'Дни рождения', icon: Icons.cake_outlined, route: AppRoutes.birthdays),
      (label: 'Абонементы', icon: Icons.card_membership_outlined, route: AppRoutes.passes),
      (label: 'Меню кафе', icon: Icons.restaurant_menu_outlined, route: AppRoutes.menu),
      (label: 'Акции', icon: Icons.local_offer_outlined, route: AppRoutes.promotions),
      (label: 'Филиалы', icon: Icons.location_on_outlined, route: AppRoutes.branchSelection),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 2.6,
      children: [
        for (final t in tiles)
          Semantics(
            button: true,
            label: t.label,
            onTap: () => Navigator.of(context).pushNamed(t.route),
            excludeSemantics: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.of(context).pushNamed(t.route),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Icon(t.icon),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Offers extends StatelessWidget {
  const _Offers({required this.snapshot});

  final V1HomeSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final news = snapshot.news.value ?? const <NewsItem>[];
    final promos = snapshot.promotions.value ?? const <PromotionOffer>[];
    final failed = snapshot.news.failed && snapshot.promotions.failed;
    final rows = <({String title, String? badge})>[
      for (final n in news.take(3)) (title: n.title, badge: 'Новость'),
      for (final p in promos.take(3)) (title: p.title, badge: p.badgeLabel),
    ].take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Предложения', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (failed)
          const Text('Предложения временно недоступны. Потяните вниз, чтобы обновить.')
        else if (rows.isEmpty)
          const Text('Сейчас новых предложений нет.')
        else
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(row.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: row.badge == null ? null : Text(row.badge!),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context).pushNamed(AppRoutes.promotions),
              ),
            ),
      ],
    );
  }
}

class _Family extends StatelessWidget {
  const _Family({required this.snapshot, required this.today});

  final V1HomeSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final children = <Child>[...(snapshot.children.value ?? const <Child>[])];
    final upcoming = children
        .map((c) => (child: c, date: nextBirthday(c, today)))
        .where((e) => e.date != null)
        .toList()
      ..sort((a, b) => a.date!.compareTo(b.date!));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Семья', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (snapshot.children.failed)
          const Text('Дети временно недоступны.')
        else if (children.isEmpty)
          Row(
            children: [
              const Expanded(child: Text('Добавьте ребёнка, чтобы видеть его праздники.')),
              TextButton(
                onPressed: () => Navigator.of(context).pushNamed(AppRoutes.profile),
                child: const Text('В профиль'),
              ),
            ],
          )
        else ...[
          Wrap(
            spacing: 8,
            children: [for (final c in children) Chip(label: Text(c.name))],
          ),
          const SizedBox(height: 8),
          for (final e in upcoming.take(3))
            Text('${e.child.name}: день рождения ${_fmt(e.date!)}'),
        ],
      ],
    );
  }
}
