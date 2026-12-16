import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/nested_navigation.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../../core/services/external_link_service.dart';
import '../../../contacts/domain/branch_contact_links.dart';
import '../../../tickets/presentation/sheets/ticket_prices_sheet.dart';
import '../../domain/branch_option.dart';
import 'figma_branch_details.dart';

class BranchDetailsPage extends StatelessWidget {
  const BranchDetailsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ServiceRegistry.selectedBranchController,
      builder: (context, _) {
        final branch = ServiceRegistry.selectedBranchController.selectedBranch;
        return StableFutureBuilder<_BranchDetailsScreenData>(
          cacheKey: branch.id,
          futureFactory: () => _loadScreenData(branch.id),
          builder: (context, snapshot) {
            final data = snapshot.data;
            final details = data?.branch;
            final mapUrl = data?.contactLinks.mapUrl ?? '';
            final routeLabel = data?.contactLinks.routeLabel.trim() ?? '';
            final isTwoGis = routeLabel.toLowerCase() == '2гис' ||
                routeLabel.toLowerCase() == '2gis';
            return FigmaBranchDetails(
              loading: snapshot.connectionState == ConnectionState.waiting,
              branch: details,
              mapTitle: isTwoGis
                  ? 'Маршрут в 2ГИС'
                  : routeLabel.isEmpty
                      ? 'Маршрут на карте'
                      : 'Маршрут · $routeLabel',
              onBack: () => popNestedOrHome(context),
              onMap: mapUrl.trim().isEmpty
                  ? null
                  : () => _handleAction(
                        context,
                        () => ExternalLinkService.openMap(mapUrl),
                      ),
              onCall: details == null || details.phone.trim().isEmpty
                  ? null
                  : () => _handleAction(
                        context,
                        () => ExternalLinkService.openPhone(details.phone),
                      ),
              onWhatsApp:
                  details == null || details.whatsAppPhone.trim().isEmpty
                      ? null
                      : () => _handleAction(
                            context,
                            () => ExternalLinkService.openWhatsApp(
                              details.whatsAppPhone,
                            ),
                          ),
              onPrices: () => showTicketPricesSheet(context),
            );
          },
        );
      },
    );
  }

  static Future<void> _handleAction(
    BuildContext context,
    Future<bool> Function() action,
  ) async {
    final success = await action();
    if (!context.mounted || success) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Не удалось открыть ссылку. Попробуйте позже.')),
    );
  }

  Future<_BranchDetailsScreenData> _loadScreenData(String branchId) async {
    final branchFuture = ServiceRegistry.branchRepository.getBranch(branchId);
    final contactLinksFuture = ServiceRegistry.contactLinksRepository
        .getForBranch(branchId)
        .then<BranchContactLinks?>((value) => value)
        .catchError((_) => null);
    final branch = await branchFuture;
    final contactLinks =
        await contactLinksFuture ?? _buildFallbackContactLinks(branch);
    ServiceRegistry.selectedBranchController.syncSelectedBranch(branch);
    return _BranchDetailsScreenData(branch: branch, contactLinks: contactLinks);
  }

  BranchContactLinks _buildFallbackContactLinks(BranchOption branch) {
    return BranchContactLinks(
      branchId: branch.id,
      address: branch.address,
      phone: branch.phone,
      whatsAppPhone: branch.whatsAppPhone,
      mapUrl: '',
      routeLabel: '',
    );
  }
}

class _BranchDetailsScreenData {
  const _BranchDetailsScreenData({
    required this.branch,
    required this.contactLinks,
  });

  final BranchOption branch;
  final BranchContactLinks contactLinks;
}
