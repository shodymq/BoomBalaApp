import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/glass_bottom_sheet.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../prices_rules/data/api_prices_rules_repository.dart';
import '../../../prices_rules/domain/prices_rules_repository.dart';
import '../../domain/branch_ticket_config.dart';
import '../../domain/ticket_config_repository.dart';

/// Read-only prices for the selected branch, from the public API
/// (`/branches/{id}/tickets`). Nothing here can create a payment or a ticket.
Future<void> showTicketPricesSheet(
  BuildContext context, {
  TicketConfigRepository? repository,
  PricesRulesRepository? rulesRepository,
}) {
  return showGlassBottomSheet<void>(
    context: context,
    title: AppL10n.of(context).t('Цены и касса', 'Бағалар және касса'),
    builder: (ctx, scroll) => TicketPricesBody(
      scroll: scroll,
      repository: repository ?? ServiceRegistry.ticketConfigRepository,
      rulesRepository:
          rulesRepository ??
          ApiPricesRulesRepository(apiClient: ServiceRegistry.apiClient),
    ),
  );
}

class TicketPricesBody extends StatefulWidget {
  const TicketPricesBody({
    super.key,
    required this.scroll,
    required this.repository,
    this.rulesRepository,
  });

  final ScrollController scroll;
  final TicketConfigRepository repository;
  final PricesRulesRepository? rulesRepository;

  @override
  State<TicketPricesBody> createState() => _TicketPricesBodyState();
}

class _TicketPricesBodyState extends State<TicketPricesBody> {
  late Future<BranchTicketConfig> _future = _load();

  /// Visit rules from the API. Optional: any failure just hides the block
  /// (no seed fallback outside development).
  late final Future<List<String>> _rules = _loadRules();

  Future<List<String>> _loadRules() async {
    try {
      final id = ServiceRegistry.selectedBranchController.selectedBranch.id;
      final r = await widget.rulesRepository?.getForBranch(id);
      return r?.rules ?? const <String>[];
    } catch (_) {
      return const <String>[];
    }
  }

  Future<BranchTicketConfig> _load() => widget.repository.getForBranch(
    ServiceRegistry.selectedBranchController.selectedBranch.id,
  );

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    final branch = ServiceRegistry.selectedBranchController.selectedBranch;
    // The sheet shell already scrolls (it owns the ScrollController).
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SKSpacing.x5,
        SKSpacing.x2,
        SKSpacing.x5,
        SKSpacing.x6,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.t(
              'Билеты покупаются в центре на кассе. Онлайн-оплата пока недоступна.',
              'Билеттер орталықтағы кассада сатылады. Онлайн төлем әзірге қолжетімсіз.',
            ),
            style: SKTextStyles.body.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: SKSpacing.x4),
          FutureBuilder<BranchTicketConfig>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(SKSpacing.x5),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError || snap.data == null) {
                return Column(
                  children: [
                    Text(
                      l.t(
                        'Не удалось загрузить цены. Уточните их на кассе или по телефону филиала.',
                        'Бағаларды жүктеу мүмкін болмады. Оларды кассада немесе филиал телефоны бойынша нақтылаңыз.',
                      ),
                      style: SKTextStyles.body,
                    ),
                    const SizedBox(height: SKSpacing.x3),
                    SecondaryButton(
                      label: l.t('Повторить', 'Қайталау'),
                      onPressed: () => setState(() => _future = _load()),
                    ),
                  ],
                );
              }
              final cfg = snap.data!;
              if (cfg.items.isEmpty) {
                return Text(
                  l.t(
                    'Для этого филиала цены пока не опубликованы.',
                    'Бұл филиал үшін бағалар әзірге жарияланбаған.',
                  ),
                  style: SKTextStyles.body,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final item in cfg.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: SKSpacing.x3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.title, style: SKTextStyles.h3),
                                if (item.description.trim().isNotEmpty)
                                  Text(
                                    item.description,
                                    style: SKTextStyles.body.copyWith(
                                      color: c.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: SKSpacing.x3),
                          Text('${item.priceTenge} ₸', style: SKTextStyles.h3),
                        ],
                      ),
                    ),
                  for (final note in cfg.notes)
                    Padding(
                      padding: const EdgeInsets.only(top: SKSpacing.x1),
                      child: Text(
                        note,
                        style: SKTextStyles.body.copyWith(
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          FutureBuilder<List<String>>(
            future: _rules,
            builder: (context, snap) {
              final rules = snap.data ?? const <String>[];
              if (rules.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: SKSpacing.x4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.t('Правила посещения', 'Келу ережелері'),
                      style: SKTextStyles.h3,
                    ),
                    const SizedBox(height: SKSpacing.x2),
                    for (final rule in rules)
                      Padding(
                        padding: const EdgeInsets.only(bottom: SKSpacing.x1),
                        child: Text('• $rule', style: SKTextStyles.body),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: SKSpacing.x5),
          if (branch.address.trim().isNotEmpty)
            Text(branch.address, style: SKTextStyles.body),
          if (branch.workingHours.trim().isNotEmpty)
            Text(
              branch.workingHours,
              style: SKTextStyles.body.copyWith(color: c.textSecondary),
            ),
          const SizedBox(height: SKSpacing.x4),
          PrimaryButton(
            label: l.t('Контакты филиала', 'Филиал байланыстары'),
            icon: Icons.place_rounded,
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pushNamed(AppRoutes.branchDetails);
            },
          ),
        ],
      ),
    );
  }
}
