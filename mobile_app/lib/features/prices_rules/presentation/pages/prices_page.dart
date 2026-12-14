import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/widgets/star_kids_root_navigation.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../tickets/presentation/sheets/ticket_prices_sheet.dart';
import '../../data/api_prices_rules_repository.dart';

/// "Цены" root tab (Play Hub MVP). Read-only prices and visit rules for the
/// selected branch, from the same public API as the ticket prices sheet. It
/// never starts a payment or issues a ticket.
class PricesPage extends StatefulWidget {
  const PricesPage({super.key});

  @override
  State<PricesPage> createState() => _PricesPageState();
}

class _PricesPageState extends State<PricesPage> {
  // Owned here (not created in build) so it is disposed with the page.
  final ScrollController _sheetScroll = ScrollController();
  late final ApiPricesRulesRepository _rulesRepository =
      ApiPricesRulesRepository(apiClient: ServiceRegistry.apiClient);

  @override
  void dispose() {
    _sheetScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    final branch = ServiceRegistry.selectedBranchController.selectedBranch;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          key: const ValueKey('prices-scroll'),
          padding: const EdgeInsets.only(top: SKSpacing.x5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: SKSpacing.x5),
                child: Semantics(
                  header: true,
                  child: Text(
                    l.t('Цены и касса', 'Бағалар және касса'),
                    style: SKTextStyles.d3.copyWith(color: c.textPrimary),
                  ),
                ),
              ),
              if (branch.name.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      SKSpacing.x5, SKSpacing.x1, SKSpacing.x5, 0),
                  child: Text(
                    branch.name,
                    style: SKTextStyles.body.copyWith(color: c.textSecondary),
                  ),
                ),
              TicketPricesBody(
                scroll: _sheetScroll,
                repository: ServiceRegistry.ticketConfigRepository,
                rulesRepository: _rulesRepository,
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const StarKidsRootNavigation(current: 'prices'),
    );
  }
}
