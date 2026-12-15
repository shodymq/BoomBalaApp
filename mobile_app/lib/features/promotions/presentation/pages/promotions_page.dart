import 'package:flutter/material.dart';
import '../../../../app/config/app_environment.dart';
import '../../../../core/l10n/app_l10n.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/glass_app_bar.dart';
import '../../../../core/design_system/widgets/glass_card.dart';
import '../../../../core/design_system/widgets/glass_floating_button.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/design_system/widgets/star_kids_content_block_card.dart';
import '../../../../core/design_system/widgets/star_kids_motion.dart';
import '../../../../core/design_system/widgets/star_kids_promo_card.dart';
import '../../../../core/design_system/widgets/star_kids_section_header.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../content/domain/public_content_block.dart';
import '../../../requests/domain/request_type.dart';
import '../../../requests/presentation/models/request_page_args.dart';
import '../../domain/promotion_offer.dart';
import '../../domain/promotion_repository.dart';

class PromotionsPage extends StatelessWidget {
  const PromotionsPage({super.key, this.promotionRepository});

  /// Injectable for tests and screenshots; defaults to the live repository.
  final PromotionRepository? promotionRepository;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ServiceRegistry.selectedBranchController,
      builder: (context, _) {
        final branch = ServiceRegistry.selectedBranchController.selectedBranch;

        return Scaffold(
          extendBody: true,
          appBar: GlassAppBar(
            leading: GlassIconButton(
              icon: Icons.arrow_back_rounded,
              tooltip: 'Назад',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Center(
              child: Text(
                AppL10n.of(context).t('Акции', 'Акциялар'),
                style: SKTextStyles.h2.copyWith(color: SKColors.grape800),
              ),
            ),
            trailing: GlassIconButton(
              icon: Icons.swap_horiz_rounded,
              tooltip: AppL10n.of(
                context,
              ).t('Сменить филиал', 'Филиалды ауыстыру'),
              onPressed: () =>
                  Navigator.of(context).pushNamed(AppRoutes.branchSelection),
            ),
          ),
          body: Stack(
            children: [
              StableFutureBuilder<_PromotionsScreenData>(
                cacheKey: branch.id,
                futureFactory: () => _loadScreenData(branch.id),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const StarKidsContentSwitcher(
                      child: Center(
                        key: ValueKey('promotions-loading'),
                        child: CircularProgressIndicator(),
                      ),
                    );
                  }

                  if (snapshot.hasError) {
                    return StarKidsContentSwitcher(
                      child: _PromotionsStateView(
                        key: const ValueKey('promotions-error'),
                        title: AppL10n.of(context).t(
                          'Акции пока недоступны',
                          'Акциялар әзірге қолжетімсіз',
                        ),
                        description: AppL10n.of(context).t(
                          'Не удалось загрузить предложения. Попробуйте открыть экран позже.',
                          'Ұсыныстар жүктелмеді. Экранды кейінірек ашып көріңіз.',
                        ),
                        actionLabel: AppL10n.of(
                          context,
                        ).t('Выбрать другой филиал', 'Басқа филиалды таңдау'),
                        onActionTap: () => Navigator.of(
                          context,
                        ).pushNamed(AppRoutes.branchSelection),
                      ),
                    );
                  }

                  final data = snapshot.data ??
                      _PromotionsScreenData(
                        branch: branch,
                        promotions: <PromotionOffer>[],
                        contentBlocks: <PublicContentBlock>[],
                      );
                  final promotions = data.promotions;
                  if (promotions.isEmpty) {
                    return StarKidsContentSwitcher(
                      child: _PromotionsStateView(
                        key: const ValueKey('promotions-empty'),
                        title: AppL10n.of(context).t(
                          'Скоро появятся новые предложения',
                          'Жаңа ұсыныстар жақын арада пайда болады',
                        ),
                        description: AppL10n.of(context).t(
                          'Для выбранного филиала сейчас нет активных предложений.',
                          'Таңдалған филиал үшін қазір белсенді ұсыныстар жоқ.',
                        ),
                        actionLabel: AppL10n.of(
                          context,
                        ).t('Сменить филиал', 'Филиалды ауыстыру'),
                        onActionTap: () => Navigator.of(
                          context,
                        ).pushNamed(AppRoutes.branchSelection),
                      ),
                    );
                  }

                  return StarKidsContentSwitcher(
                    child: ListView(
                      key: ValueKey('promotions-loaded-${data.branch.id}'),
                      padding: EdgeInsets.fromLTRB(
                        SKSpacing.x5,
                        SKSpacing.x4,
                        SKSpacing.x5,
                        MediaQuery.viewPaddingOf(context).bottom + 88,
                      ),
                      children: [
                        _PromotionsHero(branch: data.branch),
                        const SizedBox(height: SKSpacing.x6),
                        StarKidsSectionHeader(
                          title: AppL10n.of(context).t(
                            'Предложения для ${data.branch.shortLabel}',
                            '${data.branch.shortLabel} үшін ұсыныстар',
                          ),
                          description: AppL10n.of(context).t(
                            'Действующие предложения выбранного филиала.',
                            'Таңдалған филиалдың қолданыстағы ұсыныстары.',
                          ),
                        ),
                        const SizedBox(height: SKSpacing.x4),
                        ...promotions.asMap().entries.map(
                              (entry) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: SKSpacing.x4,
                                ),
                                child: StarKidsPromoCard(
                                  revealDelay: starKidsStaggerDelay(entry.key),
                                  title: entry.value.title,
                                  description: entry.value.description,
                                  imagePath: entry.value.imagePath,
                                  badgeLabel: entry.value.badgeLabel,
                                  actionLabel: entry.value.ctaLabel,
                                  onTap: () => Navigator.of(context).pushNamed(
                                    AppRoutes.requests,
                                    arguments: const RequestPageArgs(
                                      initialType: RequestType.birthdayRequest,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        const SizedBox(height: SKSpacing.x4),
                        if (data.contentBlocks.isNotEmpty)
                          ...data.contentBlocks.asMap().entries.map(
                                (entry) => Padding(
                                  padding: const EdgeInsets.only(
                                    bottom: SKSpacing.x3,
                                  ),
                                  child: StarKidsContentBlockCard(
                                    revealDelay:
                                        starKidsStaggerDelay(entry.key),
                                    title: entry.value.title,
                                    body: entry.value.body,
                                    label: entry.value.ctaLabel,
                                  ),
                                ),
                              )
                        else
                          const SizedBox.shrink(),
                      ],
                    ),
                  );
                },
              ),
              if (AppEnvironment.requestFormsEnabled)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    top: false,
                    child: GlassFloatingButton(
                      label: AppL10n.of(
                        context,
                      ).t('Заявка на праздник', 'Мереке өтінімі'),
                      icon: Icons.chat_bubble_rounded,
                      margin: const EdgeInsets.fromLTRB(
                        SKSpacing.gutter,
                        0,
                        SKSpacing.gutter,
                        SKSpacing.x3,
                      ),
                      onPressed: () => Navigator.of(context).pushNamed(
                        AppRoutes.requests,
                        arguments: const RequestPageArgs(
                          initialType: RequestType.birthdayRequest,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<_PromotionsScreenData> _loadScreenData(String branchId) async {
    final branchFuture =
        ServiceRegistry.branchRepository.getBranch(branchId).catchError(
              (_) => ServiceRegistry.selectedBranchController.selectedBranch,
            );
    // A failed promotions request must reach the error state; swallowing it
    // here showed "no active offers" while the device was offline.
    final promotionsFuture =
        (promotionRepository ?? ServiceRegistry.promotionRepository)
            .listPromotions(branchId);
    final contentBlocksFuture = ServiceRegistry.publicContentRepository
        .listContentBlocks(surface: 'promotions')
        .catchError((_) => const <PublicContentBlock>[]);

    // Wait on all three together so a failing request is never left
    // unobserved while an earlier one is still pending.
    final (branch, promotions, contentBlocks) = await (
      branchFuture,
      promotionsFuture,
      contentBlocksFuture,
    ).wait;
    ServiceRegistry.selectedBranchController.syncSelectedBranch(branch);

    return _PromotionsScreenData(
      branch: branch,
      promotions: promotions,
      contentBlocks: contentBlocks,
    );
  }
}

class _PromotionsHero extends StatelessWidget {
  const _PromotionsHero({required this.branch});

  final BranchOption branch;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(SKRadius.xl),
      child: ColoredBox(
        color: c.slab,
        child: Stack(
          children: [
            Positioned(
              left: -4,
              top: -8,
              child: ExcludeSemantics(
                child: Transform.rotate(
                  angle: -0.105,
                  child: Text(
                    'BOOM',
                    style: SKTextStyles.d1.copyWith(
                      fontSize: 132,
                      height: 1,
                      letterSpacing: -4,
                      color: c.slabDeep,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: BBMascotPose.megaphone.heroRight,
              bottom: BBMascotPose.megaphone.heroBottom,
              child: BBMascot(
                pose: BBMascotPose.megaphone,
                height: BBMascotPose.megaphone.heroHeight,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(SKSpacing.x5),
              child: LayoutBuilder(
                builder: (context, box) => ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: 236,
                    maxWidth:
                        box.maxWidth * BBMascotPose.megaphone.textFraction,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        branch.shortLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SKTextStyles.eyebrow.copyWith(
                          fontSize: 12,
                          color: c.sun,
                        ),
                      ),
                      const SizedBox(height: SKSpacing.x2),
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.1,
                        child: Text(
                          AppL10n.of(context).t(
                            'Предложения для вашего визита',
                            'Келуіңізге арналған ұсыныстар',
                          ),
                          style: SKTextStyles.d3.copyWith(color: c.onSlab),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PromotionsStateView extends StatelessWidget {
  const _PromotionsStateView({
    super.key,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onActionTap,
  });

  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback onActionTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(SKSpacing.x5),
        child: Center(
          child: SolidCard(
            padding: const EdgeInsets.all(SKSpacing.x5),
            radius: SKRadius.xl,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Center(
                  child: BBMascot(pose: BBMascotPose.wow, height: 140),
                ),
                const SizedBox(height: SKSpacing.x4),
                Text(
                  title,
                  style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
                ),
                const SizedBox(height: SKSpacing.x2),
                Text(
                  description,
                  style: SKTextStyles.bodyL.copyWith(
                    color: SKTheme.of(context).colors.textSecondary,
                  ),
                ),
                const SizedBox(height: SKSpacing.x4),
                SecondaryButton(
                  label: actionLabel,
                  icon: Icons.swap_horiz_rounded,
                  onPressed: onActionTap,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PromotionsScreenData {
  const _PromotionsScreenData({
    required this.branch,
    required this.promotions,
    required this.contentBlocks,
  });

  final BranchOption branch;
  final List<PromotionOffer> promotions;
  final List<PublicContentBlock> contentBlocks;
}
