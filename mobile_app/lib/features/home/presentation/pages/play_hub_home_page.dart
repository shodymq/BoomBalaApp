import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/star_kids_root_navigation.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../children/presentation/controllers/children_controller.dart';
import '../../../news/domain/news_item.dart';
import '../../../promotions/presentation/models/promotion_detail_page_args.dart';
import '../../../news/presentation/controllers/news_feed_controller.dart';

/// Play Hub MVP Home (design handoff 2026-12-10). Everything shown comes from
/// the real controllers: the selected branch, the promotions feed (CMS) and
/// the family's children. Tickets, wallet, bonus and QR are intentionally not
/// on this screen; their code stays in the legacy Home.
class PlayHubHomePage extends StatefulWidget {
  const PlayHubHomePage({
    super.key,
    this.newsController,
    this.childrenController,
  });

  final NewsFeedController? newsController;
  final ChildrenController? childrenController;

  @override
  State<PlayHubHomePage> createState() => _PlayHubHomePageState();
}

class _PlayHubHomePageState extends State<PlayHubHomePage> {
  late final NewsFeedController _news;
  late final bool _ownsNews;
  late final ChildrenController _children;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _ownsNews = widget.newsController == null;
    _news = widget.newsController ??
        NewsFeedController(
          repository: ServiceRegistry.newsRepository,
          feedKind: NewsFeedKind.promotions,
          pageSize: 3,
        );
    _children = widget.childrenController ?? ServiceRegistry.childrenController;
    unawaited(_news.bootstrap());
    unawaited(_children.load());
  }

  @override
  void dispose() {
    if (_ownsNews) _news.dispose();
    super.dispose();
  }

  Future<void> _push(String route) async {
    if (_opening) return;
    _opening = true;
    try {
      await Navigator.of(context).pushNamed(route);
    } finally {
      _opening = false;
    }
  }

  void _root(String route) {
    if (_opening) return;
    _opening = true;
    Navigator.of(context).pushReplacementNamed(route);
  }

  Future<void> _refresh() async {
    await Future.wait<void>([_news.forceRefresh(), _children.load()]);
  }

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            key: const ValueKey('play-hub-home-scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
                SKSpacing.x5, SKSpacing.x3, SKSpacing.x5, SKSpacing.x8),
            children: [
              _Header(
                onBranch: () => _push(AppRoutes.branchSelection),
                onBell: () => _push(AppRoutes.notifications),
              ),
              const SizedBox(height: SKSpacing.x4),
              _BirthdayHero(onTap: () => _root(AppRoutes.birthdays)),
              const SizedBox(height: SKSpacing.x4),
              _QuickTiles(
                onPrices: () => _root(AppRoutes.prices),
                onBranches: () => _push(AppRoutes.branchSelection),
                onPromos: () => _push(AppRoutes.promotions),
                onFamily: () => _root(AppRoutes.profile),
              ),
              const SizedBox(height: SKSpacing.x6),
              AnimatedBuilder(
                animation: _news,
                builder: (context, _) => _Specials(
                  controller: _news,
                  onAll: () => _push(AppRoutes.promotions),
                  onOpen: (item) => Navigator.of(context).pushNamed(
                    AppRoutes.promotionDetail,
                    arguments: PromotionDetailPageArgs(promotionId: item.id),
                  ),
                ),
              ),
              const SizedBox(height: SKSpacing.x4),
              AnimatedBuilder(
                animation: _children,
                builder: (context, _) => _FamilyCard(
                  controller: _children,
                  onTap: () => _root(AppRoutes.profile),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: const StarKidsRootNavigation(current: 'home'),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBranch, required this.onBell});
  final VoidCallback onBranch;
  final VoidCallback onBell;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    final branch = ServiceRegistry.selectedBranchController.selectedBranch;
    final name = branch.name.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Image.asset('assets/play_hub/logo.png',
                height: 38,
                semanticLabel: 'Boom Bala',
                errorBuilder: (_, __, ___) => Text('Boom Bala',
                    style: SKTextStyles.h2.copyWith(color: c.accent))),
            const Spacer(),
            Semantics(
              button: true,
              label: l.t('Уведомления', 'Хабарламалар'),
              excludeSemantics: true,
              child: InkWell(
                key: const ValueKey('home-bell'),
                onTap: onBell,
                customBorder: const CircleBorder(),
                child: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                      color: c.accentSoft, shape: BoxShape.circle),
                  child: Icon(Icons.notifications_none_rounded,
                      color: c.accent, size: 24),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: SKSpacing.x1),
        Semantics(
          button: true,
          label: l.t('Выбрать филиал', 'Филиалды таңдау'),
          child: InkWell(
            key: const ValueKey('home-branch'),
            onTap: onBranch,
            borderRadius: BorderRadius.circular(SKRadius.control),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: SKSpacing.tapTarget),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_on_rounded, size: 20, color: c.accent),
                  const SizedBox(width: SKSpacing.x1),
                  Flexible(
                    child: Text(
                      name.isEmpty
                          ? l.t('Выбрать филиал', 'Филиалды таңдау')
                          : name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: SKTextStyles.body.copyWith(
                          color: c.textPrimary, fontWeight: FontWeight.w500),
                    ),
                  ),
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 22, color: c.textSecondary),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BirthdayHero extends StatelessWidget {
  const _BirthdayHero({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    return Container(
      key: const ValueKey('home-hero'),
      decoration: BoxDecoration(
        color: c.slab,
        borderRadius: BorderRadius.circular(SKRadius.card),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -8,
            bottom: 0,
            top: 8,
            child: ExcludeSemantics(
              child: Image.asset('assets/play_hub/mascot.png',
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(SKSpacing.x5),
            child: Row(
              children: [
                Expanded(
                  flex: 11,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.t('День рождения', 'Туған күн'),
                        style: SKTextStyles.h1.copyWith(color: c.onSlab),
                      ),
                      Text(
                        l.t('в BoomBala!', 'BoomBala-да!'),
                        style: SKTextStyles.h1.copyWith(color: c.sun),
                      ),
                      const SizedBox(height: SKSpacing.x4),
                      _SunButton(
                        key: const ValueKey('home-hero-cta'),
                        label: l.t('Выбрать пакет', 'Пакетті таңдау'),
                        onTap: onTap,
                      ),
                    ],
                  ),
                ),
                const Expanded(flex: 9, child: SizedBox(height: 150)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SunButton extends StatelessWidget {
  const _SunButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: c.sun,
        borderRadius: BorderRadius.circular(SKRadius.button),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SKRadius.button),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                  horizontal: SKSpacing.x4, vertical: SKSpacing.x2),
              child: Text(label,
                  textAlign: TextAlign.center,
                  style: SKTextStyles.button.copyWith(color: c.onSun)),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickTiles extends StatelessWidget {
  const _QuickTiles({
    required this.onPrices,
    required this.onBranches,
    required this.onPromos,
    required this.onFamily,
  });
  final VoidCallback onPrices;
  final VoidCallback onBranches;
  final VoidCallback onPromos;
  final VoidCallback onFamily;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final tiles = <Widget>[
      _Tile(
          key: const ValueKey('tile-prices'),
          label: l.t('Цены', 'Бағалар'),
          asset: 'assets/play_hub/art_ticket.png',
          tone: _TileTone.violet,
          onTap: onPrices),
      _Tile(
          key: const ValueKey('tile-branches'),
          label: l.t('Филиалы', 'Филиалдар'),
          asset: 'assets/play_hub/art_park.png',
          tone: _TileTone.sun,
          onTap: onBranches),
      _Tile(
          key: const ValueKey('tile-promos'),
          label: l.t('Акции', 'Акциялар'),
          asset: 'assets/play_hub/art_gift.png',
          tone: _TileTone.violet,
          onTap: onPromos),
      _Tile(
          key: const ValueKey('tile-family'),
          label: l.t('Семья', 'Отбасы'),
          asset: 'assets/play_hub/art_girl.png',
          tone: _TileTone.sun,
          onTap: onFamily),
    ];
    // Four across on a regular phone; two by two when the screen is narrow or
    // the text is enlarged, so labels never clip.
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final narrow = MediaQuery.sizeOf(context).width < 340 || scale > 1.3;
    if (narrow) {
      return Column(children: [
        Row(children: [
          Expanded(child: tiles[0]),
          const SizedBox(width: SKSpacing.x2),
          Expanded(child: tiles[1])
        ]),
        const SizedBox(height: SKSpacing.x2),
        Row(children: [
          Expanded(child: tiles[2]),
          const SizedBox(width: SKSpacing.x2),
          Expanded(child: tiles[3])
        ]),
      ]);
    }
    return Row(children: [
      for (var i = 0; i < tiles.length; i++) ...[
        if (i > 0) const SizedBox(width: SKSpacing.x2),
        Expanded(child: tiles[i]),
      ]
    ]);
  }
}

enum _TileTone { violet, sun }

class _Tile extends StatelessWidget {
  const _Tile({
    super.key,
    required this.label,
    required this.asset,
    required this.tone,
    required this.onTap,
  });
  final String label;
  final String asset;
  final _TileTone tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final bg = tone == _TileTone.violet ? c.accentSoft : c.sunSoft;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(SKRadius.card),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SKRadius.card),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: SKSpacing.x1, vertical: SKSpacing.x3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(asset,
                    height: 56,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox(height: 56)),
                const SizedBox(height: SKSpacing.x2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      maxLines: 1,
                      style: SKTextStyles.small.copyWith(
                          color: c.textPrimary, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Specials extends StatelessWidget {
  const _Specials({
    required this.controller,
    required this.onAll,
    required this.onOpen,
  });
  final NewsFeedController controller;
  final VoidCallback onAll;
  final ValueChanged<NewsItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    final items = controller.items;
    final loading = controller.isLoading && items.isEmpty;
    final failed = !controller.isLoading &&
        items.isEmpty &&
        (controller.errorMessage ?? '').isNotEmpty;
    // Nothing published: hide the block instead of inventing offers.
    if (!loading && !failed && items.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const ValueKey('home-specials'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(
          title: l.t('Специальные предложения', 'Арнайы ұсыныстар'),
          action: l.t('Все акции', 'Барлық акция'),
          actionKey: const ValueKey('home-all-promos'),
          onAction: onAll,
        ),
        const SizedBox(height: SKSpacing.x2),
        if (loading)
          Container(
            key: const ValueKey('home-specials-loading'),
            height: 120,
            decoration: BoxDecoration(
              color: c.skeleton,
              borderRadius: BorderRadius.circular(SKRadius.card),
            ),
          )
        else if (failed)
          _InlineError(
            key: const ValueKey('home-specials-error'),
            text: l.t('Не удалось загрузить акции.',
                'Акцияларды жүктеу мүмкін болмады.'),
            retry: l.t('Повторить', 'Қайталау'),
            onRetry: () => unawaited(controller.forceRefresh()),
          )
        else
          _PromoCard(item: items.first, onTap: () => onOpen(items.first)),
      ],
    );
  }
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({required this.item, required this.onTap});
  final NewsItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final desc = (item.description ?? '').trim();
    return Semantics(
      button: true,
      label: item.title,
      child: Material(
        color: c.sun,
        borderRadius: BorderRadius.circular(SKRadius.card),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('home-promo-card'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(SKSpacing.x5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: SKTextStyles.h1.copyWith(color: c.onSun)),
                      if (desc.isNotEmpty) ...[
                        const SizedBox(height: SKSpacing.x1),
                        Text(desc,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: SKTextStyles.body.copyWith(color: c.onSun)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: SKSpacing.x3),
                ExcludeSemantics(
                  child: Image.asset('assets/play_hub/promo_calendar.png',
                      width: 88,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox(width: 88)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FamilyCard extends StatelessWidget {
  const _FamilyCard({required this.controller, required this.onTap});
  final ChildrenController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    final kids = controller.children;
    final has = controller.status == ChildrenStatus.success && kids.isNotEmpty;
    final subtitle = has
        ? kids.map((k) => k.name).where((n) => n.trim().isNotEmpty).join(', ')
        : l.t('Добавить ребёнка', 'Бала қосу');
    return Semantics(
      button: true,
      label: '${l.t('Моя семья', 'Менің отбасым')}. $subtitle',
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('home-family-card'),
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(SKRadius.card),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(SKRadius.card),
          child: Padding(
            padding: const EdgeInsets.all(SKSpacing.x5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.t('Моя семья', 'Менің отбасым'),
                          style:
                              SKTextStyles.h1.copyWith(color: c.textPrimary)),
                      const SizedBox(height: SKSpacing.x1),
                      Text(subtitle,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: SKTextStyles.bodyL.copyWith(
                              color: c.accent, fontWeight: FontWeight.w500)),
                    ],
                  ),
                ),
                const SizedBox(width: SKSpacing.x3),
                ExcludeSemantics(
                  child: Image.asset('assets/play_hub/art_boy.png',
                      width: 84,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => const SizedBox(width: 84)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError(
      {super.key,
      required this.text,
      required this.retry,
      required this.onRetry});
  final String text;
  final String retry;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.all(SKSpacing.x4),
      decoration: BoxDecoration(
        color: c.dangerSoft,
        borderRadius: BorderRadius.circular(SKRadius.card),
      ),
      child: Row(children: [
        Expanded(
            child: Text(text,
                style: SKTextStyles.body.copyWith(color: c.textPrimary))),
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: Text(retry),
        ),
      ]),
    );
  }
}

/// Title with a trailing text action. On one row while there is room; the
/// action drops under the title when text is enlarged or the screen is narrow.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.action,
    required this.actionKey,
    required this.onAction,
  });
  final String title;
  final String action;
  final Key actionKey;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final stacked = scale > 1.15 || MediaQuery.sizeOf(context).width < 360;
    final heading = Semantics(
      header: true,
      child: Text(title, style: SKTextStyles.h2.copyWith(color: c.textPrimary)),
    );
    final button = TextButton(
      key: actionKey,
      onPressed: onAction,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: c.accent,
        padding: const EdgeInsets.symmetric(horizontal: SKSpacing.x2),
      ),
      child: Text(action,
          style: SKTextStyles.small
              .copyWith(color: c.accent, fontWeight: FontWeight.w700)),
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading,
          Align(alignment: Alignment.centerLeft, child: button)
        ],
      );
    }
    return Row(children: [Expanded(child: heading), button]);
  }
}
