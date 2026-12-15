import 'package:flutter/material.dart';
import '../../../../core/l10n/app_l10n.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/star_kids_root_navigation.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/glass_app_bar.dart';
import '../../../../core/design_system/widgets/glass_card.dart';
import '../../../../core/design_system/widgets/glass_floating_button.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import '../../../../core/design_system/widgets/star_kids_birthday_package_card.dart';
import '../../../../core/design_system/widgets/star_kids_content_block_card.dart';
import '../../../../core/design_system/widgets/star_kids_motion.dart';
import '../../../../core/design_system/widgets/star_kids_section_header.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../content/domain/public_content_block.dart';
import '../../../requests/domain/request_type.dart';
import '../../../requests/presentation/models/request_page_args.dart';
import '../../domain/birthday_package.dart';
import '../../domain/birthday_package_repository.dart';

class BirthdaysPage extends StatelessWidget {
  const BirthdaysPage({super.key, this.packageRepository});

  /// Injectable for tests and screenshots; defaults to the live repository.
  final BirthdayPackageRepository? packageRepository;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ServiceRegistry.selectedBranchController,
      builder: (context, _) {
        final branch = ServiceRegistry.selectedBranchController.selectedBranch;
        return Scaffold(
          appBar: GlassAppBar(
            leading: const SizedBox(width: 44),
            title: Center(
              child: Text(
                AppL10n.of(context).t('Дни рождения', 'Туған күндер'),
                style: SKTextStyles.h2.copyWith(color: SKColors.grape800),
              ),
            ),
            trailing: GlassIconButton(
              icon: Icons.swap_horiz_rounded,
              tooltip: 'Сменить филиал',
              onPressed: () =>
                  Navigator.of(context).pushNamed(AppRoutes.branchSelection),
            ),
          ),
          bottomNavigationBar: const StarKidsRootNavigation(
            current: 'birthdays',
          ),
          // The CTA is docked in the layout (not floated over the list), so
          // the last card, price and text can always scroll fully into view.
          body: Column(
            children: [
              Expanded(
                child: StableFutureBuilder<_BirthdaysScreenData>(
                  cacheKey: branch.id,
                  futureFactory: () => _loadScreenData(branch.id),
                  builder: (context, snapshot) {
                    final data = snapshot.data;
                    final resolvedBranch = data?.branch ?? branch;
                    final packages =
                        data?.packages ?? const <BirthdayPackage>[];

                    if (snapshot.connectionState == ConnectionState.waiting &&
                        packages.isEmpty) {
                      return const StarKidsContentSwitcher(
                        child: Center(
                          key: ValueKey('birthdays-loading'),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }

                    if (snapshot.hasError && packages.isEmpty) {
                      return const StarKidsContentSwitcher(
                        child: _BirthdaysStateView(
                          key: ValueKey('birthdays-error'),
                          title: 'Пакеты пока недоступны',
                          description:
                              'Не удалось загрузить live-данные по пакетам праздника. Попробуйте открыть экран позже.',
                        ),
                      );
                    }

                    if (packages.isEmpty) {
                      return const StarKidsContentSwitcher(
                        child: _BirthdaysStateView(
                          key: ValueKey('birthdays-empty'),
                          title: 'Пакеты скоро появятся',
                          description:
                              'Для выбранного филиала пока нет опубликованных пакетов. Можно оставить общую заявку, и менеджер подберет формат вручную.',
                        ),
                      );
                    }

                    return StarKidsContentSwitcher(
                      child: ListView(
                        key: ValueKey('birthdays-loaded-${resolvedBranch.id}'),
                        padding: const EdgeInsets.fromLTRB(
                          SKSpacing.x5,
                          SKSpacing.x4,
                          SKSpacing.x5,
                          SKSpacing.x5,
                        ),
                        children: [
                          _BirthdayHero(chip: resolvedBranch.shortLabel),
                          const SizedBox(height: SKSpacing.x6),
                          const SizedBox(height: SKSpacing.x6),
                          StarKidsSectionHeader(
                            title: AppL10n.of(context).t('Пакеты', 'Пакеттер'),
                          ),
                          const SizedBox(height: SKSpacing.x3),
                          SizedBox(
                            // Grows with the user's text size so cards never clip.
                            height: 440 +
                                (MediaQuery.textScalerOf(context).scale(1) - 1)
                                        .clamp(0.0, 1.0) *
                                    300,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              itemCount: packages.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: SKSpacing.x3),
                              itemBuilder: (context, index) {
                                final package = packages[index];
                                return SizedBox(
                                  width: 280,
                                  child: StarKidsBirthdayPackageCard(
                                    revealDelay: starKidsStaggerDelay(index),
                                    title: package.name,
                                    priceLabel: package.priceLabel,
                                    guestLabel: package.guestLabel,
                                    description: package.description,
                                    highlights: package.highlights,
                                    imagePath: package.imagePath,
                                    isFeatured: package.isFeatured,
                                    compact: true,
                                    onActionTap: !AppEnvironment
                                            .requestFormsEnabled
                                        ? null
                                        : () => Navigator.of(context).pushNamed(
                                              AppRoutes.requests,
                                              arguments: RequestPageArgs(
                                                initialType:
                                                    RequestType.birthdayRequest,
                                                initialPackageId: package.id,
                                                initialPackage: package,
                                              ),
                                            ),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: SKSpacing.x6),
                          StarKidsSectionHeader(
                            title: AppL10n.of(
                              context,
                            ).t('Как это работает', 'Бұл қалай жұмыс істейді'),
                          ),
                          const SizedBox(height: SKSpacing.x4),
                          Column(
                            children: [
                              _IncludedRow(
                                icon: Icons.looks_one_rounded,
                                title: AppL10n.of(
                                  context,
                                ).t('Выберите пакет', 'Пакетті таңдаңыз'),
                                subtitle: AppL10n.of(context).t(
                                  'Состав и условия указаны в карточке',
                                  'Құрамы мен шарттары картада көрсетілген',
                                ),
                              ),
                              if (AppEnvironment.requestFormsEnabled) ...[
                                _IncludedRow(
                                  icon: Icons.looks_two_rounded,
                                  title: AppL10n.of(
                                    context,
                                  ).t('Оставьте заявку', 'Өтінім қалдырыңыз'),
                                  subtitle: AppL10n.of(context).t(
                                    'Дата и желаемое время, без оплаты',
                                    'Күні мен қалаған уақыты, төлемсіз',
                                  ),
                                ),
                                _IncludedRow(
                                  icon: Icons.looks_3_rounded,
                                  title: AppL10n.of(context).t(
                                    'Менеджер свяжется',
                                    'Менеджер хабарласады',
                                  ),
                                  subtitle: AppL10n.of(context).t(
                                    'Подтвердит наличие даты и условия. Заявка не является бронью',
                                    'Күннің бос екенін және шарттарды растайды. Өтінім брондау емес',
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: SKSpacing.x5),
                          if (data?.contentBlocks.isNotEmpty == true) ...[
                            const StarKidsSectionHeader(title: 'Полезно знать'),
                            const SizedBox(height: SKSpacing.x3),
                            ...data!.contentBlocks.asMap().entries.map(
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
                                ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (AppEnvironment.requestFormsEnabled)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: SKTheme.of(context).colors.bg,
                    border: Border(
                      top: BorderSide(
                        color: SKTheme.of(context).colors.hairline,
                        width: 0.5,
                      ),
                    ),
                  ),
                  child: GlassFloatingButton(
                    label: AppL10n.of(
                      context,
                    ).t('Оставить заявку', 'Өтінім қалдыру'),
                    icon: Icons.arrow_forward_rounded,
                    margin: const EdgeInsets.fromLTRB(
                      SKSpacing.gutter,
                      SKSpacing.x3,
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
            ],
          ),
        );
      },
    );
  }

  Future<_BirthdaysScreenData> _loadScreenData(String branchId) async {
    final branchFuture =
        ServiceRegistry.branchRepository.getBranch(branchId).catchError(
              (_) => ServiceRegistry.selectedBranchController.selectedBranch,
            );
    final packagesFuture =
        (packageRepository ?? ServiceRegistry.birthdayPackageRepository)
            .listPackages(branchId: branchId)
            .catchError((_) => const <BirthdayPackage>[]);
    final contentBlocksFuture = ServiceRegistry.publicContentRepository
        .listContentBlocks(surface: 'birthdays')
        .catchError((_) => const <PublicContentBlock>[]);

    final branch = await branchFuture;
    final packages = await packagesFuture;
    final contentBlocks = await contentBlocksFuture;
    ServiceRegistry.selectedBranchController.syncSelectedBranch(branch);

    return _BirthdaysScreenData(
      branch: branch,
      packages: packages,
      contentBlocks: contentBlocks,
    );
  }
}

class _IncludedRow extends StatelessWidget {
  const _IncludedRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: SKSpacing.x3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(SKRadius.md),
            ),
            child: Icon(icon, size: 22, color: c.accent),
          ),
          const SizedBox(width: SKSpacing.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: SKTextStyles.h3.copyWith(color: SKColors.grape800),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: SKTextStyles.small.copyWith(color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BirthdaysStateView extends StatelessWidget {
  const _BirthdaysStateView({
    super.key,
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BirthdaysScreenData {
  const _BirthdaysScreenData({
    required this.branch,
    required this.packages,
    required this.contentBlocks,
  });

  final BranchOption branch;
  final List<BirthdayPackage> packages;
  final List<PublicContentBlock> contentBlocks;
}

/// Violet hero with the mascot (mobile version of the site hero slab).
class _BirthdayHero extends StatelessWidget {
  const _BirthdayHero({required this.chip});

  final String chip;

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
              right: BBMascotPose.giftBalloons.heroRight,
              bottom: BBMascotPose.giftBalloons.heroBottom,
              child: BBMascot(
                pose: BBMascotPose.giftBalloons,
                height: BBMascotPose.giftBalloons.heroHeight,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(SKSpacing.x5),
              child: LayoutBuilder(
                builder: (context, box) => ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: 260,
                    maxWidth:
                        box.maxWidth * BBMascotPose.giftBalloons.textFraction,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (chip.trim().isNotEmpty) ...[
                        Text(
                          chip,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SKTextStyles.eyebrow.copyWith(
                            fontSize: 12,
                            color: c.sun,
                          ),
                        ),
                        const SizedBox(height: SKSpacing.x2),
                      ],
                      MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.1,
                        child: Text.rich(
                          TextSpan(
                            style: SKTextStyles.d3.copyWith(
                              color: c.onSlab,
                              fontSize: 24,
                            ),
                            children: [
                              TextSpan(
                                text: AppL10n.of(context).t(
                                  'Праздник, который дети ',
                                  'Балалар ұмытпайтын ',
                                ),
                              ),
                              TextSpan(
                                text: AppL10n.of(
                                  context,
                                ).t('запомнят', 'мереке'),
                                style: TextStyle(
                                  color: c.sun,
                                  decoration: TextDecoration.underline,
                                  decorationColor: c.sun,
                                  decorationThickness: 3,
                                ),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: SKSpacing.x3),
                      Text(
                        AppL10n.of(context).t(
                          AppEnvironment.requestFormsEnabled
                              ? 'Выберите программу и оставьте заявку: менеджер свяжется и уточнит детали.'
                              : 'Выберите программу: условия и состав указаны в карточках.',
                          AppEnvironment.requestFormsEnabled
                              ? 'Бағдарламаны таңдап, өтінім қалдырыңыз: менеджер хабарласып, егжей-тегжейін нақтылайды.'
                              : 'Бағдарламаны таңдаңыз: құрамы мен шарттары карточкаларда көрсетілген.',
                        ),
                        style: SKTextStyles.body.copyWith(color: c.onSlabMuted),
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
