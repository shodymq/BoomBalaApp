import 'package:flutter/material.dart';

import '../../../../app/router/app_routes.dart';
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
import '../../../tickets/presentation/models/ticket_detail_page_args.dart';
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

/// Loads one screen's data, then shows loading / error (with retry) / empty / the content.
///
/// A successful answer is always content, even when it is `null` (a branch without a menu is a real answer). Only an
/// error is shown as an error, so a failed call never looks like an empty screen.
class V1AsyncBody<T> extends StatefulWidget {
  const V1AsyncBody({
    super.key,
    required this.load,
    required this.builder,
    this.isEmpty,
    this.emptyMessage = 'Пока здесь ничего нет.',
  });

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;
  final bool Function(T data)? isEmpty;
  final String emptyMessage;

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

  void _retry() {
    setState(() {
      _future = widget.load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) return const V1StateView.loading();
        if (snapshot.hasError) {
          return V1StateView.error(error: 'Не удалось загрузить данные. Проверьте связь.', onRetry: _retry);
        }
        final data = snapshot.data as T;
        if (widget.isEmpty != null && widget.isEmpty!(data)) {
          return V1StateView.empty(message: widget.emptyMessage);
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
  const V1TicketsPage({
    super.key,
    required this.tickets,
    required this.ticketConfig,
    required this.branches,
    required this.selectedBranchId,
  });

  final IssuedTicketRepository tickets;
  final TicketConfigRepository ticketConfig;
  final BranchRepository branches;

  /// The branch the parent chose; its prices are the ones shown.
  final String Function() selectedBranchId;

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Билеты и цены',
      body: V1AsyncBody<_TicketsData>(
        load: () async {
          final list = await tickets.listIssuedTickets();
          final branchId = selectedBranchId();
          final config = branchId.isEmpty
              ? const BranchTicketConfig(branchId: '', items: [], notes: [])
              : await ticketConfig.getForBranch(branchId);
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
                  // Material keeps the tap ink visible on top of the card's decoration.
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(t.title),
                      subtitle: Text([
                        if (t.visitDate != null) 'Дата: ${_date(t.visitDate!)}',
                        t.isIssued ? 'Действителен' : 'Не действует',
                      ].join(' · ')),
                      // A valid ticket opens its QR; an unused or expired one has nothing to show at the door.
                      trailing: t.isIssued ? const Icon(Icons.qr_code_2_rounded) : null,
                      onTap: t.isIssued
                          ? () => Navigator.of(context).pushNamed(
                                AppRoutes.ticketDetail,
                                arguments: TicketDetailPageArgs(ticketId: t.ticketId),
                              )
                          : null,
                    ),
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
            if (data.plans.isEmpty)
              const Text('Варианты абонементов уточните в центре.')
            else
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
  const V1MenuPage({super.key, required this.menu, required this.branches, required this.selectedBranchId});

  final MenuRepository menu;
  final BranchRepository branches;

  /// The branch the parent chose; its menu is the one shown.
  final String Function() selectedBranchId;

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Меню кафе',
      body: V1AsyncBody<BranchMenu?>(
        load: () async {
          final branchId = selectedBranchId();
          if (branchId.isEmpty) return null;
          return menu.getForBranch(branchId);
        },
        isEmpty: (m) => m == null || m.categories.every((c) => c.items.isEmpty),
        emptyMessage: 'Меню пока не опубликовано. Уточните в центре.',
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
        emptyMessage: 'Уведомлений пока нет.',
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
