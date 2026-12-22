import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../prices_rules/data/api_prices_rules_repository.dart';
import '../../../prices_rules/domain/prices_rules_repository.dart';
import '../../domain/branch_ticket_config.dart';
import '../../domain/ticket_config_repository.dart';
import 'figma_ticket_prices.dart';

/// Read-only prices and visit rules for the selected branch.
Future<void> showTicketPricesSheet(
  BuildContext context, {
  TicketConfigRepository? repository,
  PricesRulesRepository? rulesRepository,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _TicketPricesPage(
        repository: repository ?? ServiceRegistry.ticketConfigRepository,
        rulesRepository: rulesRepository ??
            ApiPricesRulesRepository(apiClient: ServiceRegistry.apiClient),
      ),
    ),
  );
}

class _TicketPricesPage extends StatefulWidget {
  const _TicketPricesPage({
    required this.repository,
    required this.rulesRepository,
  });

  final TicketConfigRepository repository;
  final PricesRulesRepository rulesRepository;

  @override
  State<_TicketPricesPage> createState() => _TicketPricesPageState();
}

class _TicketPricesPageState extends State<_TicketPricesPage> {
  late final _branch = ServiceRegistry.selectedBranchController.selectedBranch;
  late final Future<BranchTicketConfig> _prices =
      widget.repository.getForBranch(_branch.id);
  late final Future<List<String>> _rules = _loadRules();

  Future<List<String>> _loadRules() async {
    try {
      return (await widget.rulesRepository.getForBranch(_branch.id)).rules;
    } catch (_) {
      return const [];
    }
  }

  void _showConditions(BranchTicketConfig config, List<String> rules) {
    final l = AppL10n.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(l.t('Условия посещения', 'Келу шарттары'),
            style: figmaText(22, 28, figmaInk)),
        content: SingleChildScrollView(
          child: Text(
            [
              ...config.notes,
              ...rules,
              if (_branch.address.isNotEmpty) _branch.address,
              if (_branch.workingHours.isNotEmpty) _branch.workingHours,
            ].join('\n\n'),
            style: figmaText(16, 22, figmaInk, nunito: true),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              Navigator.of(context).pushNamed(AppRoutes.branchDetails);
            },
            child: Text(l.t('Контакты филиала', 'Филиал байланыстары')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l.t('Закрыть', 'Жабу')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<BranchTicketConfig>(
        future: _prices,
        builder: (context, prices) => FutureBuilder<List<String>>(
          future: _rules,
          builder: (context, rules) {
            final config = prices.data;
            final visitRules = rules.data ?? const <String>[];
            final hasConditions = config != null &&
                (config.notes.isNotEmpty ||
                    visitRules.isNotEmpty ||
                    _branch.address.isNotEmpty ||
                    _branch.workingHours.isNotEmpty);
            return FigmaTicketPrices(
              config: config,
              rules: visitRules,
              loading: prices.connectionState == ConnectionState.waiting,
              error: prices.hasError,
              onBack: () => Navigator.of(context).pop(),
              onConditions: hasConditions
                  ? () => _showConditions(config, visitRules)
                  : null,
            );
          },
        ),
      );
}
