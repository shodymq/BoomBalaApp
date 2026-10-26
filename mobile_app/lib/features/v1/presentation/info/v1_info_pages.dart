import 'package:flutter/material.dart';

import '../../../../core/design_system/widgets/sk_card.dart';
import '../../../../core/utils/result.dart';
import '../../../branches/domain/branch_repository.dart';
import '../../../menu/domain/branch_menu.dart';
import '../../../menu/domain/menu_repository.dart';
import '../../../news/domain/news_item.dart';
import '../../../news/domain/news_repository.dart';
import '../../../passes/domain/pass.dart';
import '../../../passes/domain/pass_repository.dart';
import '../../../tickets/domain/branch_ticket_config.dart';
import '../../../tickets/domain/issued_ticket.dart';
import '../../../tickets/domain/issued_ticket_repository.dart';
import '../../../tickets/domain/ticket_config_repository.dart';
import '../pages/v1_page_scaffold.dart';
import '../widgets/v1_state_view.dart';

/// Read-only screens of V1 (tickets and prices, passes, menu, notifications). None of them starts a purchase or a payment.

String tenge(int amount) {
  final s = amount.toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(' ');
    out.write(s[i]);
  }
  return '$out ₸';
}

String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Loads one screen's data, then shows loading / error (with retry) / the content.
class V1AsyncBody<T> extends StatefulWidget {
  const V1AsyncBody({super.key, required this.load, required this.builder, this.isEmpty});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;
  final bool Function(T data)? isEmpty;

  @override
  State<V1AsyncBody<T>> createState() => _V1AsyncBodyState<T>();
}

class _V1AsyncBodyState<T> extends State<V1AsyncBody<T>> {
  late Future<T> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.load();
  }

  void _retry() => setState(() => _future = widget.load());

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const V1StateView.loading();
        if (snapshot.hasError || !snapshot.hasData) {
          return V1StateView.error(error: 'Не удалось загрузить данные. Проверьте связь.', onRetry: _retry);
        }
        final data = snapshot.data as T;
        if (widget.isEmpty != null && widget.isEmpty!(data)) {
          return const V1StateView.empty(message: 'Пока здесь ничего нет');
        }
        return widget.builder(context, data);
      },
    );
  }
}

// ── Tickets: my valid tickets and prices, no checkout ──────────────────────────────────────────────

class _TicketsData {
  const _TicketsData(this.tickets, this.config);

  final List<IssuedTicket> tickets;
  final BranchTicketConfig config;
}

class V1TicketsPage extends StatelessWidget {
  const V1TicketsPage({super.key, required this.tickets, required this.ticketConfig, required this.branches});

  final IssuedTicketRepository tickets;
  final TicketConfigRepository ticketConfig;
  final BranchRepository branches;

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Билеты и цены',
      body: V1AsyncBody<_TicketsData>(
        load: () async {
          final list = await tickets.listIssuedTickets();
          final branchList = await branches.listBranches();
          final config = branchList.isEmpty
              ? const BranchTicketConfig(branchId: '', items: [], notes: [])
              : await ticketConfig.getForBranch(branchList.first.id);
          return _TicketsData(list, config);
        },
        builder: (context, data) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Мои билеты', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (data.tickets.isEmpty)
              const Text('Действующих билетов нет.')
            else
              for (final t in data.tickets)
                SkCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.title),
                    subtitle: Text([
                      if (t.visitDate != null) 'Дата: ${_date(t.visitDate!)}',
                      t.isIssued ? 'Действителен' : 'Не действует',
                    ].join(' · ')),
                  ),
                ),
            const SizedBox(height: 20),
            Text('Цены', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (data.config.items.isEmpty)
              const Text('Цены уточните в центре.')
            else
              for (final item in data.config.items)
                SkCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.title),
                    subtitle: Text(item.description),
                    trailing: Text(tenge(item.priceTenge)),
                  ),
                ),
            const SizedBox(height: 12),
            for (final note in data.config.notes) Text(note),
            const SizedBox(height: 12),
            const Text('Покупка билетов в приложении пока недоступна. Билеты приобретаются в центре.'),
          ],
        ),
      ),
    );
  }
}

// ── Passes: my passes and plans, offline terms only ─────────────────────────────────────────────────

class _PassesData {
  const _PassesData(this.passes, this.plans);

  final List<CustomerPass> passes;
  final List<PassPlan> plans;
}

String _passStatus(CustomerPassStatus s) => switch (s) {
      CustomerPassStatus.active => 'Действует',
      CustomerPassStatus.exhausted => 'Посещения использованы',
      CustomerPassStatus.expired => 'Срок истёк',
      CustomerPassStatus.cancelled => 'Отменён',
      CustomerPassStatus.unknown => 'Статус уточните в центре',
    };

class V1PassesPage extends StatelessWidget {
  const V1PassesPage({super.key, required this.passes});

  final PassRepository passes;

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Абонементы',
      body: V1AsyncBody<_PassesData>(
        load: () async {
          final mine = await passes.listPasses();
          final plans = await passes.listPlans();
          if (mine is Failure<List<CustomerPass>>) throw StateError(mine.message);
          if (plans is Failure<List<PassPlan>>) throw StateError(plans.message);
          return _PassesData(
            (mine as Success<List<CustomerPass>>).data,
            (plans as Success<List<PassPlan>>).data,
          );
        },
        builder: (context, data) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Мои абонементы', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (data.passes.isEmpty)
              const Text('Абонементов пока нет.')
            else
              for (final p in data.passes)
                SkCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.planName),
                    subtitle: Text('${p.childName} · ${_passStatus(p.status)} · осталось ${p.remainingVisits}'),
                  ),
                ),
            const SizedBox(height: 20),
            Text('Варианты', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            for (final plan in data.plans)
              SkCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(plan.name),
                  subtitle: Text('${plan.visitLimit} посещений · ${plan.validityDays} дней'),
                  trailing: Text(tenge(plan.priceTenge)),
                ),
              ),
            const SizedBox(height: 12),
            const Text('Абонемент оформляется в центре Boom Bala. Оплата в приложении пока недоступна.'),
          ],
        ),
      ),
    );
  }
}

// ── Menu: read-only ──────────────────────────────────────────────────────────────────────────────────

class V1MenuPage extends StatelessWidget {
  const V1MenuPage({super.key, required this.menu, required this.branches});

  final MenuRepository menu;
  final BranchRepository branches;

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Меню кафе',
      body: V1AsyncBody<BranchMenu?>(
        load: () async {
          final list = await branches.listBranches();
          if (list.isEmpty) return null;
          return menu.getForBranch(list.first.id);
        },
        isEmpty: (m) => m == null || m.categories.every((c) => c.items.isEmpty),
        builder: (context, m) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            for (final c in m!.categories)
              if (c.items.isNotEmpty) ...[
                Text(c.title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                for (final item in c.items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.title),
                    trailing: Text(tenge(item.priceTenge)),
                  ),
                const SizedBox(height: 16),
              ],
          ],
        ),
      ),
    );
  }
}

// ── Notifications: history from the server ──────────────────────────────────────────────────────────

class V1NotificationsPage extends StatelessWidget {
  const V1NotificationsPage({super.key, required this.news});

  final NewsRepository news;

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Уведомления',
      body: V1AsyncBody<List<NewsItem>>(
        load: () => news.listNotificationHistory(limit: 30, offset: 0),
        isEmpty: (items) => items.isEmpty,
        builder: (context, items) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item.title),
                subtitle: item.description == null ? null : Text(item.description!),
                trailing: Text(_date(item.createdAt)),
              ),
          ],
        ),
      ),
    );
  }
}
