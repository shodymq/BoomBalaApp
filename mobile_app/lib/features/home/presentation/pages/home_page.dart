import 'dart:async';

// Legacy decorative widgets remain available to non-Home surfaces during the
// staged redesign; Home no longer renders them as primary content.
// ignore_for_file: unused_element

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/l10n/app_l10n.dart';
import 'package:intl/intl.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/star_kids_root_navigation.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/glass_drawer.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/design_system/widgets/glass_card.dart';
import '../../../../core/design_system/widgets/star_kids_cosmic_canvas.dart';
import '../../../../core/design_system/widgets/star_kids_birthday_package_card.dart';
import '../../../../core/design_system/widgets/star_kids_motion.dart';
import '../../../../core/design_system/widgets/star_kids_section_header.dart';
import '../../../../core/design_system/widgets/stable_future_builder.dart';
import '../../../birthdays/domain/birthday_package.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../children/domain/child.dart';
import '../../../children/presentation/controllers/children_controller.dart';
import '../../../news/presentation/controllers/news_feed_controller.dart';
import '../../../news/presentation/widgets/home_news_section.dart';
import '../../../promotions/domain/promotion_offer.dart';
import '../../../tickets/presentation/ticket_sales.dart';
import '../../../tickets/data/api_issued_ticket_repository.dart';
import '../../../tickets/domain/issued_ticket.dart';
import '../../../tickets/domain/issued_ticket_repository.dart';
import '../../../tickets/presentation/pages/ticket_detail_page.dart';
import '../../../visits/domain/current_visit.dart';
import '../../../visits/domain/current_visit_repository.dart';
import '../../../request_history/presentation/controllers/request_history_controller.dart';
import '../../../loyalty/presentation/controllers/loyalty_controller.dart';
import '../../../loyalty/presentation/pages/loyalty_page.dart';
import '../models/home_primary_state.dart';
import '../models/home_visit_copy.dart';
import '../widgets/home_birthday_lead_card.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.newsController,
    this.issuedTicketRepository,
    this.childrenController,
    this.nowProvider,
    this.currentVisitRepository,
    this.requestHistoryController,
    this.loyaltyController,
  });

  final NewsFeedController? newsController;
  final IssuedTicketRepository? issuedTicketRepository;
  final ChildrenController? childrenController;
  final DateTime Function()? nowProvider;
  final CurrentVisitRepository? currentVisitRepository;
  final RequestHistoryController? requestHistoryController;
  final LoyaltyController? loyaltyController;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  late final NewsFeedController _newsController;
  late final bool _ownsNewsController;
  late final IssuedTicketRepository _issuedTicketRepository;
  late final ChildrenController _childrenController;
  late final DateTime Function() _nowProvider;
  late final CurrentVisitRepository _currentVisitRepository;
  late final RequestHistoryController _requestHistoryController;
  late final bool _ownsRequestHistoryController;
  late final LoyaltyController _loyaltyController;
  bool _isOpeningDestination = false;
  List<IssuedTicket> _issuedTickets = const [];
  bool _ticketsLoading = true;
  String? _ticketsError;
  CurrentVisit? _currentVisit;
  VisitHistory? _visitHistory;
  int _secondaryRefreshVersion = 0;

  @override
  void initState() {
    super.initState();
    _ownsNewsController = widget.newsController == null;
    _newsController = widget.newsController ??
        NewsFeedController(
          repository: ServiceRegistry.newsRepository,
          feedKind: NewsFeedKind.promotions,
          pageSize: 3,
        );
    _issuedTicketRepository =
        widget.issuedTicketRepository ?? ServiceRegistry.issuedTicketRepository;
    _childrenController =
        widget.childrenController ?? ServiceRegistry.childrenController;
    _nowProvider = widget.nowProvider ?? DateTime.now;
    _currentVisitRepository =
        widget.currentVisitRepository ?? ServiceRegistry.currentVisitRepository;
    _ownsRequestHistoryController = widget.requestHistoryController == null;
    _requestHistoryController = widget.requestHistoryController ??
        RequestHistoryController(
          repository: ServiceRegistry.requestHistoryRepository,
        );
    _loyaltyController =
        widget.loyaltyController ?? ServiceRegistry.loyaltyController;
    unawaited(_loadIssuedTickets());
    unawaited(_loadVisitState());
    unawaited(_requestHistoryController.load());
    if (AppEnvironment.loyaltyEnabled) unawaited(_loyaltyController.load());
    unawaited(_childrenController.load());
  }

  Future<void> _loadIssuedTickets() async {
    if (mounted) {
      setState(() {
        _ticketsLoading = true;
        _ticketsError = null;
      });
    }
    try {
      final tickets = List<IssuedTicket>.of(
        await _issuedTicketRepository.listIssuedTickets(),
      )..sort(_compareIssuedTickets);
      if (!mounted) return;
      setState(() {
        _issuedTickets = tickets;
        _ticketsLoading = false;
      });
    } on IssuedTicketApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _ticketsLoading = false;
        _ticketsError = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ticketsLoading = false;
        _ticketsError = 'Не удалось загрузить билеты. Попробуйте еще раз.';
      });
    }
  }

  Future<void> _refreshHome() async {
    await Future.wait<void>([
      _loadIssuedTickets(),
      _childrenController.load(),
      _newsController.forceRefresh(),
      _loadVisitState(),
      _requestHistoryController.load(),
      if (AppEnvironment.loyaltyEnabled) _loyaltyController.load(),
    ]);
    if (!mounted) return;
    setState(() => _secondaryRefreshVersion++);
  }

  Future<void> _loadCurrentVisit() async {
    try {
      final visit = await _currentVisitRepository.getCurrentVisit();
      if (!mounted) return;
      setState(() => _currentVisit = visit);
    } catch (_) {
      // A visit lookup is non-critical; keep the ticket/purchase Home usable.
      if (mounted) setState(() => _currentVisit = null);
    }
  }

  Future<void> _loadVisitState() async {
    // Resolve the current admission first. The history endpoint intentionally
    // excludes an active visit, so a family inside its first visit is not
    // classified as returning before that visit has ended.
    await _loadCurrentVisit();
    try {
      final history = await _currentVisitRepository.getVisitHistory();
      if (!mounted) return;
      setState(() => _visitHistory = history);
    } catch (_) {
      // Visit history is non-critical. A failed lookup must not invent a
      // returning state or hide the ticket/checkout actions.
      if (mounted) setState(() => _visitHistory = null);
    }
  }

  @override
  void dispose() {
    if (_ownsNewsController) {
      _newsController.dispose();
    }
    if (_ownsRequestHistoryController) {
      _requestHistoryController.dispose();
    }
    super.dispose();
  }

  Future<void> _openNested(String route, {Object? arguments}) async {
    if (_isOpeningDestination) return;
    _isOpeningDestination = true;
    try {
      await Navigator.of(context).pushNamed(route, arguments: arguments);
    } finally {
      _isOpeningDestination = false;
    }
  }

  Future<void> _openTicketPurchase() async {
    if (_isOpeningDestination) return;
    _isOpeningDestination = true;
    try {
      final completed = await TicketSales.open(context);
      if (completed && mounted) {
        await Navigator.of(context).pushReplacementNamed(AppRoutes.tickets);
      }
    } finally {
      _isOpeningDestination = false;
    }
  }

  void _openRoot(String route) {
    if (_isOpeningDestination) return;
    _isOpeningDestination = true;
    Navigator.of(context).pushReplacementNamed(route);
  }

  Future<void> _openTicket(IssuedTicket ticket) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TicketDetailPage(
          ticketId: ticket.ticketId,
          initialTicket: ticket,
          repository: _issuedTicketRepository,
        ),
      ),
    );
    if (mounted) await _loadIssuedTickets();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ServiceRegistry.selectedBranchController,
      builder: (context, _) {
        final branch = ServiceRegistry.selectedBranchController.selectedBranch;

        return Scaffold(
          key: _scaffoldKey,
          extendBody: true,
          drawer: const GlassDrawer(child: _AppDrawer()),
          bottomNavigationBar: const StarKidsRootNavigation(current: 'home'),
          body: StarKidsCosmicCanvas(
            child: SafeArea(
              top: false,
              bottom: false,
              child: RefreshIndicator(
                onRefresh: _refreshHome,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverToBoxAdapter(
                      child: _HomeHeader(
                        onMenu: () => _scaffoldKey.currentState?.openDrawer(),
                        onBranch: () => _openNested(AppRoutes.branchSelection),
                        onTickets: () => _openRoot(AppRoutes.tickets),
                        onBirthdays: () => _openRoot(AppRoutes.birthdays),
                        onNotifications: () =>
                            _openNested(AppRoutes.notifications),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        SKSpacing.x5,
                        SKSpacing.x5,
                        SKSpacing.x5,
                        112.0,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildListDelegate([
                          _buildPrimarySection(context),
                          if (AppEnvironment.loyaltyEnabled) ...[
                            const SizedBox(height: SKSpacing.x5),
                            _buildLoyaltySection(context),
                          ],
                          const SizedBox(height: SKSpacing.x5),
                          _buildBirthdayLeadSection(context),
                          const SizedBox(height: SKSpacing.x5),
                          _buildBirthdaySalesSection(context),
                          const SizedBox(height: SKSpacing.x5),
                          _buildChildrenSection(context),
                          const SizedBox(height: SKSpacing.x4),
                          StableFutureBuilder<_HomeContentData>(
                            cacheKey: '${branch.id}-$_secondaryRefreshVersion',
                            futureFactory: () => _loadHomeContent(branch.id),
                            builder: (context, snapshot) {
                              final content = snapshot.data;
                              if (content == null) {
                                return const SizedBox.shrink();
                              }
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (content.promotions.isNotEmpty)
                                    _HomePromotions(
                                      promotions: content.promotions,
                                    ),
                                ],
                              );
                            },
                          ),
                          HomeNewsSection(newsController: _newsController),
                          const SizedBox(height: SKSpacing.x5),
                          _HomeQuickActions(
                            onBranchTap: () =>
                                _openNested(AppRoutes.branchDetails),
                            onBirthdayTap: () => _openRoot(AppRoutes.birthdays),
                            onMenuTap: () => _openNested(AppRoutes.menu),
                            onContactsTap: () =>
                                _openNested(AppRoutes.contacts),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPrimarySection(BuildContext context) {
    final primary = resolveHomePrimaryState(
      tickets: _issuedTickets,
      now: _nowProvider(),
      hasVisitHistory: (_visitHistory?.visitCount ?? 0) > 0,
      hasCheckedInVisit: _currentVisit != null,
    );
    final hasUpcomingTicket = _issuedTickets.any(
      (ticket) => isUpcomingIssuedTicket(ticket, homeDateOnly(_nowProvider())),
    );
    if (_ticketsLoading && _issuedTickets.isEmpty) {
      return _buildTicketsSection(context);
    }
    if (_ticketsError != null && !hasUpcomingTicket) {
      return _buildTicketsSection(context);
    }
    switch (primary.state) {
      case HomePrimaryState.checkedIn:
        return _CheckedInHero(
          key: const ValueKey('home-primary-checked-in'),
          visit: _currentVisit!,
          onOpenTickets: () => _openRoot(AppRoutes.tickets),
        );
      case HomePrimaryState.activeTicket:
        return _buildTicketsSection(context);
      case HomePrimaryState.returningFamily:
        // Returning copy is rendered only from the completed Visit history.
        return _NewFamilyHero(
          key: const ValueKey('home-primary-returning-family'),
          returning: true,
          branchName:
              ServiceRegistry.selectedBranchController.selectedBranch.name,
          visitCount: _visitHistory?.visitCount,
          lastVisitAt: _visitHistory?.lastVisitAt,
          onBuy: _openTicketPurchase,
        );
      case HomePrimaryState.newFamily:
        return KeyedSubtree(
          key: const ValueKey('home-primary-new-family'),
          child: _NewFamilyHero(
            key: const ValueKey('home-no-tickets'),
            branchName:
                ServiceRegistry.selectedBranchController.selectedBranch.name,
            onBuy: _openTicketPurchase,
          ),
        );
    }
  }

  Widget _buildTicketsSection(BuildContext context) {
    final today = homeDateOnly(_nowProvider());
    final upcoming = _issuedTickets
        .where((ticket) => isUpcomingIssuedTicket(ticket, today))
        .toList();
    if (_ticketsLoading && _issuedTickets.isEmpty) {
      return _HomeStateCard(
        key: const ValueKey('home-tickets-loading'),
        icon: Icons.confirmation_num_outlined,
        title: AppL10n.of(
          context,
        ).t('Проверяем ваши билеты', 'Билеттеріңіз тексерілуде'),
        description: 'Это займет несколько секунд.',
        showProgress: true,
      );
    }
    if (_ticketsError != null && upcoming.isEmpty) {
      return _HomeStateCard(
        key: const ValueKey('home-tickets-error'),
        icon: Icons.cloud_off_rounded,
        title: AppL10n.of(
          context,
        ).t('Билеты пока недоступны', 'Билеттер әзірге қолжетімсіз'),
        description: _ticketsError!,
        action: SecondaryButton(
          label: AppL10n.of(context).t('Повторить', 'Қайталау'),
          onPressed: _loadIssuedTickets,
        ),
        secondaryAction: PrimaryButton(
          label: TicketSales.ctaLabel(context),
          icon: Icons.arrow_forward_rounded,
          onPressed: _openTicketPurchase,
        ),
      );
    }
    if (upcoming.isEmpty) {
      return _HomeStateCard(
        key: const ValueKey('home-no-tickets'),
        icon: Icons.local_activity_outlined,
        title: AppL10n.of(
          context,
        ).t('Планируете посещение?', 'Келуді жоспарлап отырсыз ба?'),
        description: TicketSales.online
            ? 'Купите билет заранее — он появится здесь после оплаты.'
            : 'Билеты продаются на кассе центра. Здесь появятся билеты, выпущенные системой.',
        action: PrimaryButton(
          label: TicketSales.ctaLabel(context),
          icon: Icons.arrow_forward_rounded,
          onPressed: _openTicketPurchase,
        ),
      );
    }
    final ticket = upcoming.first;
    final groupedCount = upcoming.where((item) {
      return item.branchId == ticket.branchId &&
          item.visitDate?.year == ticket.visitDate?.year &&
          item.visitDate?.month == ticket.visitDate?.month &&
          item.visitDate?.day == ticket.visitDate?.day;
    }).length;
    return Column(
      key: const ValueKey('home-upcoming-ticket'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StarKidsSectionHeader(
          title: AppL10n.of(
            context,
          ).t('Ваш ближайший визит', 'Жақын арадағы келуіңіз'),
        ),
        const SizedBox(height: SKSpacing.x3),
        _HomeTicketCard(
          ticket: ticket,
          groupedCount: groupedCount,
          onOpen: () => _openTicket(ticket),
          onAllTickets: () => _openRoot(AppRoutes.tickets),
        ),
        const SizedBox(height: SKSpacing.x3),
        SecondaryButton(
          label: TicketSales.ctaLabel(context, another: true),
          icon: TicketSales.online
              ? Icons.add_rounded
              : Icons.info_outline_rounded,
          onPressed: _openTicketPurchase,
        ),
      ],
    );
  }

  Widget _buildBirthdayLeadSection(BuildContext context) {
    return AnimatedBuilder(
      animation: _requestHistoryController,
      builder: (context, _) {
        if (_requestHistoryController.status !=
            RequestHistoryViewStatus.loaded) {
          // Birthday requests are a secondary Home block. Loading or failing
          // to fetch them must never hide tickets or the purchase CTA.
          return const SizedBox.shrink();
        }

        final lead = selectActiveBirthdayLead(_requestHistoryController.items);
        if (lead == null) return const SizedBox.shrink();

        return HomeBirthdayLeadCard(
          item: lead,
          onOpen: () => _openNested(AppRoutes.myRequests),
        );
      },
    );
  }

  Widget _buildLoyaltySection(BuildContext context) {
    return AnimatedBuilder(
      animation: _loyaltyController,
      builder: (context, _) {
        switch (_loyaltyController.status) {
          case LoyaltyViewStatus.loading:
            return const SolidCard(
              key: ValueKey('home-loyalty-loading'),
              child: Row(
                children: [
                  Icon(Icons.stars_rounded),
                  SizedBox(width: SKSpacing.x3),
                  Expanded(child: Text('Загружаем бонусы')),
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ],
              ),
            );
          case LoyaltyViewStatus.error:
            return SolidCard(
              key: const ValueKey('home-loyalty-error'),
              child: Row(
                children: [
                  const Icon(Icons.stars_rounded, color: SKColors.grape700),
                  const SizedBox(width: SKSpacing.x3),
                  Expanded(
                    child: Text(
                      'Бонусы временно недоступны',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: AppL10n.of(context).t('Повторить', 'Қайталау'),
                    onPressed: _loyaltyController.load,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
            );
          case LoyaltyViewStatus.idle:
            return const SizedBox.shrink();
          case LoyaltyViewStatus.success:
            final account = _loyaltyController.account;
            return SolidCard(
              key: const ValueKey('home-loyalty-summary'),
              onTap: _openLoyalty,
              child: Row(
                children: [
                  Image.asset('assets/brand/bb2_rewards.png',
                      width: 44, height: 44, excludeFromSemantics: true),
                  const SizedBox(width: SKSpacing.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppL10n.of(context).t('Бонусы', 'Бонустар'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: SKSpacing.x1),
                        Text(
                          // Spending is a payment feature: with online
                          // payments off, show a plain balance, not
                          // "available to use".
                          AppL10n.of(context).t(
                            TicketSales.online
                                ? '${_formatBonusBalance(account?.availableBalance ?? 0)} доступно'
                                : 'Баланс: ${_formatBonusBalance(account?.availableBalance ?? 0)}',
                            TicketSales.online
                                ? '${_formatBonusBalance(account?.availableBalance ?? 0)} қолжетімді'
                                : 'Баланс: ${_formatBonusBalance(account?.availableBalance ?? 0)}',
                          ),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
            );
        }
      },
    );
  }

  Future<void> _openLoyalty() async {
    if (_isOpeningDestination) return;
    _isOpeningDestination = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LoyaltyPage(controller: _loyaltyController),
        ),
      );
    } finally {
      _isOpeningDestination = false;
    }
  }

  Widget _buildChildrenSection(BuildContext context) {
    return AnimatedBuilder(
      animation: _childrenController,
      builder: (context, _) {
        final children = _childrenController.children;
        if (_childrenController.status == ChildrenStatus.loading &&
            children.isEmpty) {
          return const _HomeStateCard(
            key: ValueKey('home-children-loading'),
            icon: Icons.child_care_rounded,
            title: 'Загружаем детей',
            description: 'Подбираем данные вашей семьи.',
            showProgress: true,
            compact: true,
          );
        }
        if (_childrenController.status == ChildrenStatus.error) {
          return _HomeStateCard(
            key: const ValueKey('home-children-error'),
            icon: Icons.child_friendly_rounded,
            title: 'Данные детей недоступны',
            description: TicketSales.online
                ? 'Билеты и покупка остаются доступны.'
                : 'Ваши билеты и заявки доступны, данные детей можно загрузить повторно.',
            action: SecondaryButton(
              label: AppL10n.of(context).t('Повторить', 'Қайталау'),
              onPressed: _childrenController.retry,
            ),
            compact: true,
          );
        }
        if (children.isEmpty) {
          return _HomeStateCard(
            key: const ValueKey('home-children-empty'),
            icon: Icons.child_care_rounded,
            title: 'Дети',
            description:
                'Добавьте ребёнка, чтобы получать предложения к дню рождения.',
            action: SecondaryButton(
              label: 'Открыть профиль',
              onPressed: () => _openRoot(AppRoutes.profile),
            ),
            compact: true,
          );
        }
        return SolidCard(
          key: const ValueKey('home-children-success'),
          child: Row(
            children: [
              const _HomeSectionIcon(icon: Icons.child_care_rounded),
              const SizedBox(width: SKSpacing.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Дети',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: SKSpacing.x1),
                    Text(
                      _childrenLabel(children),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Открыть профиль',
                onPressed: () => _openRoot(AppRoutes.profile),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBirthdaySalesSection(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        _childrenController,
        _requestHistoryController,
      ]),
      builder: (context, _) {
        if (_requestHistoryController.status ==
            RequestHistoryViewStatus.loading) {
          return const SizedBox.shrink();
        }
        final activeLead =
            _requestHistoryController.status == RequestHistoryViewStatus.loaded
                ? selectActiveBirthdayLead(_requestHistoryController.items)
                : null;
        if (activeLead != null) {
          // The lead card above already represents the active sales funnel;
          // avoid showing a second birthday CTA beside it.
          return const SizedBox.shrink();
        }

        final birthday = resolveHomeBirthdayContext(
          children: _childrenController.children,
          now: _nowProvider(),
        );
        return _BirthdaySalesCard(
          key: const ValueKey('home-birthday-sales'),
          birthday: birthday,
          now: _nowProvider(),
          onOpen: () => _openRoot(AppRoutes.birthdays),
        );
      },
    );
  }

  Future<_HomeContentData> _loadHomeContent(String branchId) async {
    final branchFuture =
        ServiceRegistry.branchRepository.getBranch(branchId).catchError(
              (_) => ServiceRegistry.selectedBranchController.selectedBranch,
            );
    final promotionsFuture = ServiceRegistry.promotionRepository
        .listPromotions(branchId)
        .catchError((_) => const <PromotionOffer>[]);

    final branch = await branchFuture;
    final promotions = await promotionsFuture;
    ServiceRegistry.selectedBranchController.syncSelectedBranch(branch);

    return _HomeContentData(branch: branch, promotions: promotions);
  }
}

String _childrenLabel(List<Child> children) {
  final names = children.map((child) => child.name).take(3).join(', ');
  if (children.length <= 3) return names;
  return '$names и ещё ${children.length - 3}';
}

int _compareIssuedTickets(IssuedTicket a, IssuedTicket b) {
  if (a.visitDate == null && b.visitDate == null) return 0;
  if (a.visitDate == null) return 1;
  if (b.visitDate == null) return -1;
  return a.visitDate!.compareTo(b.visitDate!);
}

class _BirthdaySalesCard extends StatelessWidget {
  const _BirthdaySalesCard({
    super.key,
    required this.birthday,
    required this.now,
    required this.onOpen,
  });

  final HomeBirthdayContext? birthday;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final child = birthday?.child;
    final days = birthday?.nextBirthday.difference(homeDateOnly(now)).inDays;
    final l = AppL10n.of(context);
    final when = days == null
        ? null
        : days == 0
            ? l.t('сегодня', 'бүгін')
            : l.t('через $days ${_ruDays(days)}', '$days күннен кейін');
    // Site "perks" panel: sun-100 surface, grape text, rounded-[2rem].
    return Container(
      padding: const EdgeInsets.all(SKSpacing.x5),
      decoration: BoxDecoration(
        color: c.sunSoft,
        borderRadius: BorderRadius.circular(SKRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: c.sun,
                  borderRadius: BorderRadius.circular(SKRadius.md),
                ),
                child: Icon(Icons.cake_rounded, color: c.onSun),
              ),
              const SizedBox(width: SKSpacing.x3),
              Expanded(
                child: Text(
                  child == null
                      ? AppL10n.of(context).t(
                          'День рождения в Boom Bala',
                          'Boom Bala-дағы туған күн',
                        )
                      : l.t(
                          '${child.name} скоро ${birthday!.birthdayAge} ${_ruYears(birthday!.birthdayAge)}',
                          '${child.name} жақында ${birthday!.birthdayAge} жасқа толады',
                        ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
                ),
              ),
            ],
          ),
          const SizedBox(height: SKSpacing.x3),
          Text(
            child == null
                ? AppL10n.of(context).t(
                    'Посмотрите программы и оставьте заявку менеджеру.',
                    'Бағдарламаларды қарап, менеджерге өтінім қалдырыңыз.',
                  )
                : l.t(
                    'День рождения $when. Подберите праздник в Boom Bala.',
                    'Туған күні $when. Boom Bala-дан мереке таңдаңыз.',
                  ),
            style: SKTextStyles.bodyL.copyWith(color: SKColors.grape900),
          ),
          const SizedBox(height: SKSpacing.x4),
          PrimaryButton(
            label: AppL10n.of(
              context,
            ).t('Посмотреть праздники', 'Мерекелерді қарау'),
            icon: Icons.arrow_forward_rounded,
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}

class _BrandHeroCard extends StatelessWidget {
  const _BrandHeroCard({
    required this.title,
    required this.lines,
    required this.cta,
    required this.onCta,
    this.eyebrow,
  });

  final String title;
  final List<String> lines;
  final String cta;
  final VoidCallback onCta;
  final String? eyebrow;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [SKColors.brandTop, SKColors.brandBottom],
        ),
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (eyebrow != null && eyebrow!.trim().isNotEmpty) ...[
            Text(eyebrow!,
                style: SKTextStyles.small.copyWith(color: Colors.white70)),
            const SizedBox(height: 8),
          ],
          Text(title, style: SKTextStyles.h1.copyWith(color: Colors.white)),
          for (final line in lines) ...[
            const SizedBox(height: 6),
            Text(line,
                style: SKTextStyles.body.copyWith(color: Colors.white70)),
          ],
          const SizedBox(height: 16),
          PrimaryButton(
            label: cta,
            tone: BBButtonVariant.accent,
            size: SKButtonSize.md,
            onPressed: onCta,
          ),
        ],
      ),
    );
  }
}

class _CheckedInHero extends StatelessWidget {
  const _CheckedInHero({
    super.key,
    required this.visit,
    required this.onOpenTickets,
  });

  final CurrentVisit visit;
  final VoidCallback onOpenTickets;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat('HH:mm').format(visit.startedAt.toLocal());
    return _BrandHeroCard(
      eyebrow: _visitStatusLabel(context, visit.status),
      title: AppL10n.of(
        context,
      ).t('Вы сейчас в Boom Bala', 'Сіз қазір Boom Bala-дасыз'),
      lines: ['$time · ${visit.branchName}'],
      cta: AppL10n.of(context).t('Открыть билеты', 'Билеттерді ашу'),
      onCta: onOpenTickets,
    );
  }
}

class _NewFamilyHero extends StatelessWidget {
  const _NewFamilyHero({
    super.key,
    required this.onBuy,
    this.returning = false,
    this.branchName,
    this.visitCount,
    this.lastVisitAt,
  });

  final VoidCallback onBuy;
  final bool returning;
  final String? branchName;
  final int? visitCount;
  final DateTime? lastVisitAt;

  @override
  Widget build(BuildContext context) {
    final branchLabel = branchName?.trim();
    final lines = <String>[];
    if (returning) {
      if (visitCount != null && visitCount! > 0) {
        lines.add('Вы были у нас ${formatVisitCount(visitCount!)}');
      }
      if (lastVisitAt != null) {
        lines.add('Последний визит — ${formatLastVisitDate(lastVisitAt!)}');
      }
    } else {
      lines.add(
        AppL10n.of(context).t(
          TicketSales.online
              ? 'Выберите дату и оформите первый билет Boom Bala.'
              : 'Узнайте цены и режим работы филиала перед визитом.',
          TicketSales.online
              ? 'Күнді таңдап, алғашқы Boom Bala билетін рәсімдеңіз.'
              : 'Келер алдында бағаны және филиалдың жұмыс уақытын біліңіз.',
        ),
      );
    }
    return _BrandHeroCard(
      eyebrow: branchLabel,
      title: returning
          ? AppL10n.of(context).t('С возвращением', 'Қайта оралуыңызбен')
          : AppL10n.of(
              context,
            ).t('Планируете посещение?', 'Келуді жоспарлап отырсыз ба?'),
      lines: lines,
      cta: TicketSales.ctaLabel(context),
      onCta: onBuy,
    );
  }
}

class _HomeTicketCard extends StatelessWidget {
  const _HomeTicketCard({
    required this.ticket,
    required this.groupedCount,
    required this.onOpen,
    required this.onAllTickets,
  });

  final IssuedTicket ticket;
  final int groupedCount;
  final VoidCallback onOpen;
  final VoidCallback onAllTickets;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final dateLabel = ticket.visitDate == null
        ? 'Дата уточняется'
        : DateFormat('dd.MM.yyyy').format(ticket.visitDate!);
    final countLabel = groupedCount > 1 ? '$groupedCount билета · ' : '';

    return SolidCard(
      padding: const EdgeInsets.all(SKSpacing.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  ticket.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
                ),
              ),
              const SizedBox(width: SKSpacing.x2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SKSpacing.x2,
                  vertical: SKSpacing.x1,
                ),
                decoration: BoxDecoration(
                  color: c.successSoft,
                  borderRadius: BorderRadius.circular(SKRadius.pill),
                ),
                child: Text(
                  AppL10n.of(context).t('Действует', 'Жарамды'),
                  style: SKTextStyles.nav.copyWith(
                    color: c.success,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: SKSpacing.x4),
          _TicketMetaRow(
            icon: Icons.calendar_today_rounded,
            text: '$countLabel$dateLabel',
          ),
          const SizedBox(height: SKSpacing.x2),
          _TicketMetaRow(
            icon: Icons.location_on_outlined,
            text: ticket.branchName,
          ),
          const SizedBox(height: SKSpacing.x2),
          _TicketMetaRow(
            icon: Icons.confirmation_num_outlined,
            text: ticket.ticketNumber,
          ),
          const SizedBox(height: SKSpacing.x4),
          PrimaryButton(
            label: AppL10n.of(context).t('Открыть билет', 'Билетті ашу'),
            icon: Icons.arrow_forward_rounded,
            onPressed: onOpen,
          ),
          const SizedBox(height: SKSpacing.x2),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: onAllTickets,
              style: TextButton.styleFrom(
                foregroundColor: c.accent,
                textStyle: SKTextStyles.button.copyWith(fontSize: 15),
              ),
              child: Text(
                AppL10n.of(context).t('Все билеты', 'Барлық билеттер'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TicketMetaRow extends StatelessWidget {
  const _TicketMetaRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Row(
      children: [
        Icon(icon, size: 18, color: c.textTertiary),
        const SizedBox(width: SKSpacing.x2),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

/// A small set of real entry points keeps discovery useful without turning
/// Home into a catalogue. Each tile leads to an existing route.
class _HomeQuickActions extends StatelessWidget {
  const _HomeQuickActions({
    required this.onBranchTap,
    required this.onBirthdayTap,
    required this.onMenuTap,
    required this.onContactsTap,
  });

  final VoidCallback onBranchTap;
  final VoidCallback onBirthdayTap;
  final VoidCallback onMenuTap;
  final VoidCallback onContactsTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StarKidsSectionHeader(title: AppL10n.of(context).t('Ещё', 'Тағы')),
        const SizedBox(height: SKSpacing.x3),
        GridView.count(
          crossAxisCount: 2,
          crossAxisSpacing: SKSpacing.x3,
          mainAxisSpacing: SKSpacing.x3,
          // Keep enough vertical room for the two-line editorial copy on
          // compact simulator/test widths.
          childAspectRatio: 1.0,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            _QuickActionTile(
              icon: Icons.map_outlined,
              title: AppL10n.of(
                context,
              ).t('Филиал и маршрут', 'Филиал және бағыт'),
              subtitle: AppL10n.of(context).t(
                'Как доехать и что внутри',
                'Қалай жетуге болады, ішінде не бар',
              ),
              gradientColors: const [Color(0xFFECE3FF), Color(0xFFF5F0FF)],
              onTap: onBranchTap,
            ),
            _QuickActionTile(
              icon: Icons.cake_outlined,
              title: AppL10n.of(context).t('Дни рождения', 'Туған күндер'),
              subtitle: AppL10n.of(
                context,
              ).t('Пакеты и заявка', 'Пакеттер мен өтінім'),
              gradientColors: const [Color(0xFFECE3FF), Color(0xFFF5F0FF)],
              onTap: onBirthdayTap,
            ),
            _QuickActionTile(
              icon: Icons.restaurant_outlined,
              title: AppL10n.of(context).t('Меню', 'Мәзір'),
              subtitle: AppL10n.of(
                context,
              ).t('Еда и напитки', 'Тағам мен сусындар'),
              gradientColors: const [Color(0xFFECE3FF), Color(0xFFF5F0FF)],
              onTap: onMenuTap,
            ),
            _QuickActionTile(
              icon: Icons.phone_outlined,
              title: AppL10n.of(context).t('Контакты', 'Байланыс'),
              subtitle: AppL10n.of(
                context,
              ).t('WhatsApp и звонок', 'WhatsApp және қоңырау'),
              gradientColors: const [Color(0xFFECE3FF), Color(0xFFF5F0FF)],
              onTap: onContactsTap,
            ),
          ],
        ),
      ],
    );
  }
}

class _HomeFeaturedPackage extends StatelessWidget {
  const _HomeFeaturedPackage({required this.package, required this.onOpen});

  final BirthdayPackage package;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StarKidsSectionHeader(
          title: 'Главный пакет',
          actionLabel: 'Все пакеты',
          onActionTap: onOpen,
        ),
        const SizedBox(height: SKSpacing.x3),
        StarKidsBirthdayPackageCard(
          title: package.name,
          priceLabel: package.priceLabel,
          guestLabel: package.guestLabel,
          description: package.description,
          highlights: package.highlights,
          imagePath: package.imagePath,
          isFeatured: package.isFeatured,
          compact: true,
          onActionTap: onOpen,
        ),
      ],
    );
  }
}

class _HomeStateCard extends StatelessWidget {
  const _HomeStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.action,
    this.secondaryAction,
    this.showProgress = false,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final Widget? action;
  final Widget? secondaryAction;
  final bool showProgress;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return SolidCard(
      padding: EdgeInsets.all(compact ? SKSpacing.x3 : SKSpacing.x4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _HomeSectionIcon(icon: icon),
          const SizedBox(width: SKSpacing.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: SKSpacing.x1),
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                if (showProgress) ...[
                  const SizedBox(height: SKSpacing.x3),
                  const LinearProgressIndicator(minHeight: 3),
                ],
                if (action != null) ...[
                  const SizedBox(height: SKSpacing.x3),
                  action!,
                ],
                if (secondaryAction != null) ...[
                  const SizedBox(height: SKSpacing.x2),
                  secondaryAction!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HomeSectionIcon extends StatelessWidget {
  const _HomeSectionIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(SKRadius.md),
      ),
      child: Icon(icon, color: c.accent),
    );
  }
}

class _HomePromotions extends StatelessWidget {
  const _HomePromotions({required this.promotions});

  final List<PromotionOffer> promotions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const StarKidsSectionHeader(title: 'Для вашей следующей поездки'),
        const SizedBox(height: SKSpacing.x3),
        ...promotions.take(2).map(
              (promotion) => Padding(
                padding: const EdgeInsets.only(bottom: SKSpacing.x3),
                child: SolidCard(
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.promotions),
                  child: Row(
                    children: [
                      const _HomeSectionIcon(icon: Icons.local_offer_outlined),
                      const SizedBox(width: SKSpacing.x3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              promotion.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: SKSpacing.x1),
                            Text(
                              promotion.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.onMenu,
    required this.onBranch,
    required this.onTickets,
    required this.onBirthdays,
    required this.onNotifications,
  });

  final VoidCallback onMenu;
  final VoidCallback onBranch;
  final VoidCallback onTickets;
  final VoidCallback onBirthdays;
  final VoidCallback onNotifications;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [SKColors.brandTop, SKColors.brandBottom],
          ),
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 0, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: l.t('Меню', 'Мәзір'),
                        onPressed: onMenu,
                        icon:
                            const Icon(Icons.menu_rounded, color: Colors.white),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ListenableBuilder(
                          listenable: ServiceRegistry.profileController,
                          builder: (context, _) {
                            final name = ServiceRegistry
                                .profileController.profile?.firstName
                                ?.trim();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l.t('Привет,', 'Сәлем,'),
                                  style: SKTextStyles.small
                                      .copyWith(color: Colors.white70),
                                ),
                                Text(
                                  name == null || name.isEmpty
                                      ? l.t('Семья BoomBala', 'BoomBala отбасы')
                                      : name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: SKTextStyles.h1
                                      .copyWith(color: Colors.white),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: l.t('Уведомления', 'Хабарландырулар'),
                        onPressed: onNotifications,
                        icon: const Icon(Icons.notifications_none_rounded,
                            color: Colors.white),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 104,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _HomeStory(
                        image: 'assets/brand/bb2_park.png',
                        label: l.t('Наш парк', 'Біздің парк'),
                        width: 200,
                        colors: const [Color(0xFFFF9A3C), Color(0xFFD9541A)],
                        onTap: onBranch,
                      ),
                      if (TicketSales.online) ...[
                        const SizedBox(width: 8),
                        _HomeStory(
                          image: 'assets/brand/bb2_ticket.png',
                          label: l.t('Билеты', 'Билеттер'),
                          width: 100,
                          colors: const [Color(0xFFFFE066), Color(0xFFFFB300)],
                          onTap: onTickets,
                        ),
                      ],
                      const SizedBox(width: 8),
                      _HomeStory(
                        image: 'assets/brand/bb2_cake.png',
                        label: l.t('Праздники', 'Мерекелер'),
                        width: 100,
                        colors: const [Color(0xFFE2C7FF), Color(0xFFA56BFF)],
                        onTap: onBirthdays,
                      ),
                      const SizedBox(width: 16),
                    ],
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

class _HomeStory extends StatelessWidget {
  const _HomeStory({
    required this.image,
    required this.label,
    required this.width,
    required this.colors,
    required this.onTap,
  });

  final String image;
  final String label;
  final double width;
  final List<Color> colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Material(
          color: Colors.transparent,
          child: Ink(
            width: width,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: colors,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: InkWell(
              onTap: onTap,
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Image.asset(image,
                        width: width == 200 ? 108 : 72,
                        height: width == 200 ? 108 : 72,
                        cacheWidth: width == 200 ? 324 : 216,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true),
                  ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 6,
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SKTextStyles.h3.copyWith(
                            color: SKColors.brandDeep, fontSize: 14)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppDrawer extends StatelessWidget {
  const _AppDrawer();

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(
            SKSpacing.x6,
            SKSpacing.x6,
            SKSpacing.x6,
            SKSpacing.x4,
          ),
          child: BBLogo(height: 40),
        ),
        Divider(color: c.hairline, height: 1, thickness: 0.5),
        const SizedBox(height: SKSpacing.x2),
        GlassDrawerRow(
          icon: Icons.person_outline_rounded,
          label: AppL10n.of(context).t('Профиль', 'Профиль'),
          onTap: () {
            final navigator = Navigator.of(context);
            navigator.pop();
            navigator.pushReplacementNamed(AppRoutes.profile);
          },
        ),
        GlassDrawerRow(
          icon: Icons.storefront_outlined,
          label: AppL10n.of(context).t('О филиале', 'Филиал туралы'),
          onTap: () {
            final navigator = Navigator.of(context);
            navigator.pop();
            navigator.pushNamed(AppRoutes.branchDetails);
          },
        ),
        GlassDrawerRow(
          icon: Icons.history_rounded,
          label: AppL10n.of(context).t('История заявок', 'Өтінімдер тарихы'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).pushNamed(AppRoutes.myRequests);
          },
        ),
        GlassDrawerRow(
          icon: Icons.local_offer_outlined,
          label: AppL10n.of(context).t('Акции', 'Акциялар'),
          onTap: () {
            final navigator = Navigator.of(context);
            navigator.pop();
            navigator.pushReplacementNamed(AppRoutes.promotions);
          },
        ),
        GlassDrawerRow(
          icon: Icons.call_outlined,
          label: AppL10n.of(context).t('Контакты', 'Байланыс'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).pushNamed(AppRoutes.contacts);
          },
        ),
        GlassDrawerRow(
          icon: Icons.notifications_none_rounded,
          label: AppL10n.of(context).t('Уведомления', 'Хабарландырулар'),
          onTap: () {
            Navigator.pop(context);
            Navigator.of(context).pushNamed(AppRoutes.notifications);
          },
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.gradientColors,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  // Kept for call-site compatibility; the brand tile is a single flat surface.
  final List<Color> gradientColors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return StarKidsReveal(
      child: StarKidsPressEffect(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(SKRadius.lg),
            border: Border.all(color: c.hairline),
            boxShadow: SKShadows.soft,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(SKRadius.lg),
            child: InkWell(
              borderRadius: BorderRadius.circular(SKRadius.lg),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(SKSpacing.x4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: BorderRadius.circular(SKRadius.md),
                      ),
                      child: Icon(icon, color: c.accent, size: 24),
                    ),
                    const Spacer(),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: SKTextStyles.h3.copyWith(color: SKColors.grape800),
                    ),
                    const SizedBox(height: SKSpacing.x1),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: SKTextStyles.small.copyWith(
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeContentData {
  const _HomeContentData({required this.branch, required this.promotions});

  final BranchOption branch;
  final List<PromotionOffer> promotions;
}

String _formatBonusBalance(int value) {
  final raw = value.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < raw.length; index++) {
    if (index > 0 && (raw.length - index) % 3 == 0) buffer.write(' ');
    buffer.write(raw[index]);
  }
  return buffer.toString();
}

String _visitStatusLabel(BuildContext context, String status) {
  final l = AppL10n.of(context);
  return switch (status) {
    'active' => l.t('Визит активен', 'Келу белсенді'),
    'completed' => l.t('Визит завершён', 'Келу аяқталды'),
    _ => status,
  };
}

String _ruDays(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'день';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'дня';
  return 'дней';
}

String _ruYears(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'год';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'года';
  return 'лет';
}
