import 'package:flutter/material.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/figma_root_navigation.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../content/domain/public_content_block.dart';
import '../../../requests/domain/request_type.dart';
import '../../../requests/presentation/models/request_page_args.dart';
import '../../domain/promotion_offer.dart';
import '../../domain/promotion_repository.dart';
import '../models/promotion_detail_page_args.dart';
import 'figma_promotions.dart';

class PromotionsPage extends StatelessWidget {
  const PromotionsPage({super.key, this.promotionRepository});

  final PromotionRepository? promotionRepository;

  @override
  Widget build(BuildContext context) {
    final controller = ServiceRegistry.selectedBranchController;
    final l = AppL10n.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) =>
          StableFutureBuilder<(List<PromotionOffer>, List<PublicContentBlock>)>(
        cacheKey: controller.selectedBranchId,
        futureFactory: () => (
          (promotionRepository ?? ServiceRegistry.promotionRepository)
              .listPromotions(controller.selectedBranchId),
          ServiceRegistry.publicContentRepository
              .listContentBlocks(surface: 'promotions')
              .catchError((_) => const <PublicContentBlock>[]),
        ).wait,
        builder: (context, snapshot) {
          final offers = snapshot.data?.$1 ?? const <PromotionOffer>[];
          final blocks = snapshot.data?.$2 ?? const <PublicContentBlock>[];
          return FigmaScreen(
            title: l.t('Акции', 'Акциялар'),
            footer: const FigmaRootNavigation(current: 'home'),
            body: snapshot.connectionState == ConnectionState.waiting
                ? const Center(child: CircularProgressIndicator())
                : snapshot.hasError || offers.isEmpty
                    ? Center(
                        child: Text(
                          snapshot.hasError
                              ? l.t('Акции пока недоступны',
                                  'Акциялар әзірге қолжетімсіз')
                              : l.t('Скоро появятся новые предложения',
                                  'Жаңа ұсыныстар жақын арада пайда болады'),
                          key: snapshot.hasError
                              ? const ValueKey('promotions-error')
                              : null,
                          style:
                              figmaText(18, 24, figmaColor(context, figmaInk)),
                        ),
                      )
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        children: [
                          for (final entry in offers.asMap().entries) ...[
                            FigmaPromoCard(
                              offer: entry.value,
                              index: entry.key,
                              onTap: () => Navigator.of(context).pushNamed(
                                AppRoutes.promotionDetail,
                                arguments: PromotionDetailPageArgs(
                                  promotionId: entry.value.id,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          for (final block in blocks)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text('${block.title}\n${block.body}',
                                  style: figmaText(
                                      16, 22, figmaColor(context, figmaInk),
                                      nunito: true)),
                            ),
                          if (AppEnvironment.requestFormsEnabled)
                            TextButton(
                              onPressed: () => Navigator.of(context).pushNamed(
                                AppRoutes.requests,
                                arguments: const RequestPageArgs(
                                  initialType: RequestType.birthdayRequest,
                                ),
                              ),
                              child: Text(
                                  l.t('Заявка на праздник', 'Мереке өтінімі')),
                            ),
                        ],
                      ),
          );
        },
      ),
    );
  }
}
