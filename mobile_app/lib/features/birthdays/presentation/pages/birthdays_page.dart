import 'package:flutter/material.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/figma_root_navigation.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../content/domain/public_content_block.dart';
import '../../../requests/domain/request_type.dart';
import '../../../requests/presentation/models/request_page_args.dart';
import '../../domain/birthday_package.dart';
import '../../domain/birthday_package_repository.dart';
import 'figma_birthday.dart';

class BirthdaysPage extends StatelessWidget {
  const BirthdaysPage({super.key, this.packageRepository});

  final BirthdayPackageRepository? packageRepository;

  void _request(BuildContext context, [BirthdayPackage? package]) {
    Navigator.of(context).pushNamed(
      AppRoutes.requests,
      arguments: RequestPageArgs(
        initialType: RequestType.birthdayRequest,
        initialPackageId: package?.id,
        initialPackage: package,
      ),
    );
  }

  void _packages(BuildContext context, List<BirthdayPackage> packages,
      [String? initialId]) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => FigmaBirthdayPackages(
          packages: packages,
          initialId: initialId,
          onBack: () => Navigator.of(context).pop(),
          onContinue: AppEnvironment.requestFormsEnabled
              ? (package) => _request(context, package)
              : null,
          onDetails: (package) => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (context) => FigmaBirthdayDetail(
                package: package,
                onBack: () => Navigator.of(context).pop(),
                onContinue: AppEnvironment.requestFormsEnabled
                    ? () => _request(context, package)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = ServiceRegistry.selectedBranchController;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => StableFutureBuilder<_BirthdayData>(
        cacheKey: controller.selectedBranchId,
        futureFactory: () => _load(controller.selectedBranchId),
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (snapshot.connectionState == ConnectionState.waiting ||
              snapshot.hasError ||
              data == null) {
            return FigmaScreen(
              titleTop: 54,
              title: AppL10n.of(context).t('Праздники', 'Мерекелер'),
              footer: const FigmaRootNavigation(current: 'gift'),
              body: snapshot.connectionState == ConnectionState.waiting
                  ? const Center(child: CircularProgressIndicator())
                  : Center(
                      child: Text(
                          AppL10n.of(context).t('Пакеты пока недоступны.',
                              'Пакеттер әзірге қолжетімсіз.'),
                          style: figmaText(18, 24, figmaInk))),
            );
          }
          return FigmaBirthdayOverview(
            packages: data.packages,
            content: data.content,
            onRequest: AppEnvironment.requestFormsEnabled
                ? () => _request(context)
                : null,
            footer: const FigmaRootNavigation(current: 'gift'),
            onPackages: () => _packages(context, data.packages),
            onPackage: (package) =>
                _packages(context, data.packages, package.id),
          );
        },
      ),
    );
  }

  Future<_BirthdayData> _load(String branchId) async {
    final branch =
        ServiceRegistry.branchRepository.getBranch(branchId).catchError(
              (_) => ServiceRegistry.selectedBranchController.selectedBranch,
            );
    final packages =
        (packageRepository ?? ServiceRegistry.birthdayPackageRepository)
            .listPackages(branchId: branchId);
    final content = ServiceRegistry.publicContentRepository
        .listContentBlocks(surface: 'birthdays')
        .catchError((_) => const <PublicContentBlock>[]);
    final (
      BranchOption resolved,
      List<BirthdayPackage> items,
      List<PublicContentBlock> blocks
    ) = await (branch, packages, content).wait;
    ServiceRegistry.selectedBranchController.syncSelectedBranch(resolved);
    return _BirthdayData(items, blocks);
  }
}

class _BirthdayData {
  const _BirthdayData(this.packages, this.content);

  final List<BirthdayPackage> packages;
  final List<PublicContentBlock> content;
}
