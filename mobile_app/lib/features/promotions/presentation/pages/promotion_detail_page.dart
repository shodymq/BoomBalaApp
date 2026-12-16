import 'package:flutter/material.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../requests/domain/request_type.dart';
import '../../../requests/presentation/models/request_page_args.dart';
import '../../domain/promotion_offer.dart';
import '../models/promotion_detail_page_args.dart';
import 'figma_promotions.dart';

class PromotionDetailPage extends StatelessWidget {
  const PromotionDetailPage({super.key, required this.args});

  final PromotionDetailPageArgs args;

  @override
  Widget build(BuildContext context) {
    final branch = ServiceRegistry.selectedBranchController.selectedBranch;
    return StableFutureBuilder<PromotionOffer?>(
      cacheKey: '${branch.id}:${args.promotionId}',
      futureFactory: () async {
        final offers =
            await ServiceRegistry.promotionRepository.listPromotions(branch.id);
        for (final offer in offers) {
          if (offer.id == args.promotionId) return offer;
        }
        return null;
      },
      builder: (context, snapshot) {
        final offer = snapshot.data;
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const FigmaScreen(
              title: 'Акция', body: Center(child: CircularProgressIndicator()));
        }
        if (offer == null) {
          return const FigmaScreen(
              title: 'Акция',
              body: Center(child: Text('Акция больше недоступна.')));
        }
        return FigmaPromotionDetail(
          offer: offer,
          onBack: () => Navigator.of(context).maybePop(),
          onAction: !AppEnvironment.requestFormsEnabled
              ? null
              : () => Navigator.of(context).pushNamed(
                    AppRoutes.requests,
                    arguments: const RequestPageArgs(
                      initialType: RequestType.birthdayRequest,
                    ),
                  ),
        );
      },
    );
  }
}
