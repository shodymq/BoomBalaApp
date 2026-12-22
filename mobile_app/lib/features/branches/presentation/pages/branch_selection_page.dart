import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/router/nested_navigation.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../../core/services/external_link_service.dart';
import '../../domain/branch_option.dart';
import 'figma_branch_selection.dart';

class BranchSelectionPage extends StatelessWidget {
  const BranchSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = ServiceRegistry.selectedBranchController;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => StableFutureBuilder<List<BranchOption>>(
        cacheKey: 'branch-list',
        futureFactory: ServiceRegistry.branchRepository.listBranches,
        builder: (context, snapshot) => FigmaBranchSelection(
          branches: snapshot.data ?? const [],
          selectedId: controller.selectedBranchId,
          loading: snapshot.connectionState == ConnectionState.waiting,
          error: snapshot.hasError,
          onBack: () => popNestedOrHome(context),
          onSelect: (branch) async {
            try {
              await controller.selectBranch(branch.id);
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Не удалось выбрать филиал.')),
                );
              }
              return;
            }
            if (!context.mounted) return;
            final navigator = Navigator.of(context);
            if (navigator.canPop()) {
              navigator.pop();
            } else {
              navigator.pushReplacementNamed(AppRoutes.home);
            }
          },
          onMap: (branch) async {
            var opened = false;
            try {
              final links = await ServiceRegistry.contactLinksRepository
                  .getForBranch(branch.id);
              if (links.mapUrl.trim().isNotEmpty) {
                opened = await ExternalLinkService.openMap(links.mapUrl);
              }
            } catch (_) {
              opened = false;
            }
            if (!opened && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Маршрут пока недоступен.')),
              );
            }
          },
        ),
      ),
    );
  }
}
