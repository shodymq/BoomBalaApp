import '../../../../core/figma/figma_entries.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/figma_root_navigation.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../children/presentation/controllers/children_controller.dart';
import '../../../profile/presentation/controllers/profile_controller.dart';
import '../../../profile/presentation/pages/figma_family.dart';
import '../../../tickets/presentation/sheets/ticket_prices_sheet.dart';
import '../../../tickets/presentation/ticket_sales.dart';

/// A birthday room shown in the Home rooms row.
class HomeRoomItem {
  const HomeRoomItem(this.name, this.art);

  final String name;
  final String art;
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.profileController,
    this.childrenController,
    this.onOpenPrices,
    this.bonusBalance,
    this.onOpenBonuses,
    this.hasUnreadNotifications = false,
    this.rooms,
    this.onOpenRooms,
    this.onOpenRoom,
    this.questProgress,
    this.onOpenQuests,
    this.onContinueBooking,
    this.onOpenQr,
  });

  final ProfileController? profileController;
  final ChildrenController? childrenController;
  final VoidCallback? onOpenPrices;

  /// The blocks below follow Figma 50:2. Each one is drawn only when the
  /// caller provides its data, so a build without them keeps the V1 layout.
  final int? bonusBalance;
  final VoidCallback? onOpenBonuses;
  final bool hasUnreadNotifications;
  final List<HomeRoomItem>? rooms;
  final VoidCallback? onOpenRooms;
  final ValueChanged<HomeRoomItem>? onOpenRoom;
  final ({int done, int total})? questProgress;
  final VoidCallback? onOpenQuests;
  final VoidCallback? onContinueBooking;
  final VoidCallback? onOpenQr;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final ProfileController _profile =
      widget.profileController ?? ServiceRegistry.profileController;

  @override
  void initState() {
    super.initState();
    _profile.addListener(_profileChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _profile.load();
    });
  }

  void _profileChanged() {
    // The profile route can reload this controller while its widgets mount.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _profile.removeListener(_profileChanged);
    super.dispose();
  }

  void _open(String route) => Navigator.of(context).pushNamed(route);

  void _openPrices() {
    if (widget.onOpenPrices != null) {
      widget.onOpenPrices!();
    } else {
      showTicketPricesSheet(context);
    }
  }

  void _openFamily() {
    final children =
        widget.childrenController ?? ServiceRegistry.childrenController;
    children.load();
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => FigmaFamilyPage(controller: children),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final dark = figmaIsDark(context);
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    final figmaTiles = widget.bonusBalance != null;
    final compareText = Text(
      TicketSales.ctaLabel(context),
      maxLines: largeText ? null : 1,
      style: figmaText(24, 28, Colors.white),
    );
    final top =
        (MediaQuery.paddingOf(context).top - 44).clamp(0.0, double.infinity);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: dark ? figmaDarkBackground : figmaBackground,
        bottomNavigationBar:
            FigmaRootNavigation(current: 'home', onQr: widget.onOpenQr),
        body: Builder(
          builder: (context) {
            final name = _profile.profile?.firstName?.trim();
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 262 + top,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                      ),
                      borderRadius: BorderRadius.vertical(
                        bottom: Radius.circular(40),
                      ),
                    ),
                  ),
                ),
                SingleChildScrollView(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 52 + top, 16,
                        24 + (widget.onContinueBooking != null ? 57 : 0)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(l.t('Привет,', 'Сәлем,'),
                                        style: figmaText(14, 18, Colors.white70,
                                            weight: 600, nunito: true)),
                                    Text(
                                      name == null || name.isEmpty
                                          ? l.t('Пользователь', 'Пайдаланушы')
                                          : name,
                                      style: figmaText(24, 28, Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                              if (widget.bonusBalance != null) ...[
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: _BonusPill(
                                    balance: widget.bonusBalance!,
                                    dark: dark,
                                    onTap: widget.onOpenBonuses,
                                  ),
                                ),
                                const SizedBox(width: 10),
                              ],
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Semantics(
                                  button: true,
                                  label: l.t('Уведомления', 'Хабарландырулар'),
                                  child: GestureDetector(
                                    onTap: () => _open(AppRoutes.notifications),
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: dark
                                            ? figmaDarkSurface
                                            : const Color(0x2effffff),
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        alignment: Alignment.center,
                                        children: [
                                          SvgPicture.asset(
                                            'assets/images/figma_home_bell.svg',
                                            width: 24,
                                            height: 24,
                                            excludeFromSemantics: true,
                                          ),
                                          if (widget.hasUnreadNotifications)
                                            Positioned(
                                              top: -4,
                                              left: 20,
                                              child: Container(
                                                width: 9,
                                                height: 9,
                                                decoration: BoxDecoration(
                                                  color:
                                                      const Color(0xffff4d6a),
                                                  shape: BoxShape.circle,
                                                  border: Border.all(
                                                      color: const Color(
                                                          0xff7a32e8),
                                                      width: 1.5),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              const _HomeStory(
                                width: 200,
                                colors: [Color(0xffff9a3c), Color(0xffd9541a)],
                                image: 'assets/images/figma_home_scene.png',
                                imageSize: 120,
                              ),
                              const SizedBox(width: 8),
                              _HomeStory(
                                width: 100,
                                colors: const [
                                  Color(0xffffe066),
                                  Color(0xffffb300)
                                ],
                                image: 'assets/images/figma_home_ticket.png',
                                imageSize: 80,
                                label: l.t('Билеты', 'Билеттер'),
                                hint: l.t('Цены на вход', 'Кіру бағалары'),
                                onTap: _openPrices,
                              ),
                              const SizedBox(width: 8),
                              _HomeStory(
                                width: 100,
                                colors: const [
                                  Color(0xffe2c7ff),
                                  Color(0xffa56bff)
                                ],
                                image: 'assets/images/figma_home_cake.png',
                                imageSize: 80,
                                label: l.t('Праздники', 'Мерекелер'),
                                onTap: () => _open(AppRoutes.birthdays),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Semantics(
                          button: true,
                          child: GestureDetector(
                            onTap: _openPrices,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 76),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xff8a3cff),
                                    Color(0xff5a1fc8)
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(26),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x593a1380),
                                    offset: Offset(0, 8),
                                    blurRadius: 20,
                                    spreadRadius: -4,
                                  ),
                                ],
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(26),
                                child: Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 24, vertical: 8),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Padding(
                                              padding: EdgeInsets.only(
                                                  right: largeText ? 0 : 76),
                                              child: largeText
                                                  ? compareText
                                                  : FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: compareText,
                                                    ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!largeText)
                                      Positioned(
                                        right: 16,
                                        top: -2,
                                        child: Image.asset(
                                            'assets/images/figma_home_ticket.png',
                                            width: 84,
                                            height: 84,
                                            excludeFromSemantics: true),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 26),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final columns = largeText
                                ? 1
                                : constraints.maxWidth >= 330 &&
                                        MediaQuery.textScalerOf(context)
                                                .scale(16) <=
                                            18
                                    ? 3
                                    : 2;
                            final width = (constraints.maxWidth -
                                    (columns - 1) * (columns == 3 ? 11 : 12)) /
                                columns;
                            final cards = <Widget>[
                              _HomeCard(
                                label: l.t('Билеты', 'Билеттер'),
                                image: 'assets/images/figma_home_ticket.png',
                                blob:
                                    'assets/images/figma_home_blob_ticket.svg',
                                onTap: () => _open(AppRoutes.tickets),
                              ),
                              _HomeCard(
                                key: const ValueKey('home-birthdays'),
                                label: l.t('Праздники', 'Мерекелер'),
                                image: 'assets/images/figma_home_cake.png',
                                blob: 'assets/images/figma_home_blob_cake.svg',
                                onTap: () => _open(AppRoutes.birthdays),
                              ),
                              if (figmaTiles)
                                _HomeCard(
                                  label: l.t('Бонусы', 'Бонустар'),
                                  image:
                                      'assets/images/figma_profile_loyalty.png',
                                  blob:
                                      'assets/images/figma_home_blob_bonus.svg',
                                  onTap: widget.onOpenBonuses ?? () {},
                                ),
                            ];
                            final entries = FigmaEntries.maybeOf(context);
                            final extras = <Widget>[
                              _HomeCard(
                                label: l.t('Акции', 'Акциялар'),
                                image: 'assets/images/figma_promo_gift.png',
                                blob: 'assets/images/figma_home_blob_bonus.svg',
                                onTap: () => _open(AppRoutes.promotions),
                              ),
                              _HomeCard(
                                label: l.t('Филиалы', 'Бөлімшелер'),
                                image:
                                    'assets/images/figma_branch_entrance.png',
                                blob: 'assets/images/figma_home_blob_cake.svg',
                                onTap: () => _open(AppRoutes.branchSelection),
                              ),
                              _HomeCard(
                                label: l.t('Семья', 'Отбасы'),
                                image: 'assets/images/figma_promo_heart.png',
                                blob: 'assets/images/figma_home_blob_bonus.svg',
                                onTap: _openFamily,
                              ),
                              if (entries?.onAttractions != null)
                                _HomeCard(
                                  label: l.t('Аттракционы', 'Аттракциондар'),
                                  image: 'assets/images/gen/8e8b3fb17ad1.png',
                                  blob:
                                      'assets/images/figma_home_blob_ticket.svg',
                                  onTap: entries!.onAttractions!,
                                ),
                              if (entries?.onMenu != null)
                                _HomeCard(
                                  label: l.t('Меню кафе', 'Кафе мәзірі'),
                                  image: 'assets/images/gen/a848a8f604c6.png',
                                  blob:
                                      'assets/images/figma_home_blob_bonus.svg',
                                  onTap: entries!.onMenu!,
                                ),
                              if (entries?.onFaq != null)
                                _HomeCard(
                                  label: l.t('Вопросы', 'Сұрақтар'),
                                  image:
                                      'assets/images/figma_profile_support.png',
                                  blob:
                                      'assets/images/figma_home_blob_cake.svg',
                                  onTap: entries!.onFaq!,
                                ),
                            ];
                            if (!figmaTiles) cards.insertAll(2, [extras.first]);
                            final rest =
                                figmaTiles ? extras : extras.sublist(1);
                            Widget grid(List<Widget> items) => Wrap(
                                  spacing: columns == 3 ? 11 : 12,
                                  runSpacing: 12,
                                  children: [
                                    for (final card in items)
                                      SizedBox(width: width, child: card),
                                  ],
                                );
                            if (!figmaTiles) return grid([...cards, ...rest]);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                grid(cards),
                                if (widget.rooms != null) ...[
                                  const SizedBox(height: 6),
                                  _RoomsRow(
                                    rooms: widget.rooms!,
                                    onAll: widget.onOpenRooms,
                                    onOpen: widget.onOpenRoom,
                                  ),
                                ],
                                if (widget.questProgress != null) ...[
                                  const SizedBox(height: 8),
                                  _QuestsCard(
                                    progress: widget.questProgress!,
                                    onTap: widget.onOpenQuests,
                                  ),
                                ],
                                const SizedBox(height: 20),
                                grid(rest),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                if (widget.onContinueBooking != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: -33,
                    height: 90,
                    child: _BookingBar(
                      label: l.t(
                          'Продолжить бронирование', 'Брондауды жалғастыру'),
                      onTap: widget.onContinueBooking!,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BonusPill extends StatelessWidget {
  const _BonusPill(
      {required this.balance, required this.dark, required this.onTap});

  final int balance;
  final bool dark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: onTap != null,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 80,
            height: 44,
            decoration: BoxDecoration(
              color: dark ? figmaDarkSurface : const Color(0x2effffff),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 6,
                  top: 7,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: const BoxDecoration(
                        color: Colors.white, shape: BoxShape.circle),
                  ),
                ),
                Positioned(
                  left: 8,
                  top: 9,
                  child: Image.asset('assets/images/figma_profile_loyalty.png',
                      width: 26, height: 26, excludeFromSemantics: true),
                ),
                Positioned(
                  left: 41,
                  top: 10,
                  width: 36,
                  child: Text('$balance',
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: figmaText(18, 24, Colors.white)),
                ),
              ],
            ),
          ),
        ),
      );
}

class _RoomsRow extends StatelessWidget {
  const _RoomsRow({required this.rooms, this.onAll, this.onOpen});

  final List<HomeRoomItem> rooms;
  final VoidCallback? onAll;
  final ValueChanged<HomeRoomItem>? onOpen;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final dark = figmaIsDark(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(l.t('Комнаты для праздника', 'Мереке бөлмелері'),
                    style: figmaText(19, 23, figmaColor(context, figmaInk))),
              ),
              Semantics(
                button: onAll != null,
                child: GestureDetector(
                  onTap: onAll,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(l.t('Все ›', 'Барлығы ›'),
                        textAlign: TextAlign.right,
                        style: figmaText(
                            14, 20, dark ? figmaDarkHeading : figmaPurple,
                            weight: 700, nunito: true)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            children: [
              for (final room in rooms) ...[
                Semantics(
                  button: onOpen != null,
                  label: room.name,
                  child: GestureDetector(
                    onTap: onOpen == null ? null : () => onOpen!(room),
                    child: Container(
                      width: 112,
                      height: 128,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: figmaSurface(context),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x17481b94),
                              offset: Offset(0, 6),
                              blurRadius: 16,
                              spreadRadius: -2),
                        ],
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: 12,
                            top: 6,
                            child: Image.asset(room.art,
                                width: 88,
                                height: 88,
                                excludeFromSemantics: true),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            top: 98,
                            child: Text(room.name,
                                textAlign: TextAlign.center,
                                style: figmaText(
                                    13, 18, figmaColor(context, figmaInk),
                                    weight: 700, nunito: true)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _QuestsCard extends StatelessWidget {
  const _QuestsCard({required this.progress, this.onTap});

  final ({int done, int total}) progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    const ink = Color(0xff2a0c63);
    final fill = progress.total == 0
        ? 0.0
        : (progress.done / progress.total).clamp(0.0, 1.0);
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 60,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xffffe066), Color(0xffffb300)],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x40481b94),
                  offset: Offset(0, 8),
                  blurRadius: 20,
                  spreadRadius: -4),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: 6,
                top: -2,
                child: Image.asset('assets/images/figma_promo_gift.png',
                    width: 64, height: 64, excludeFromSemantics: true),
              ),
              Positioned(
                left: 18,
                top: 8,
                child: Text(l.t('Первые шаги', 'Алғашқы қадамдар'),
                    style: figmaText(18, 24, ink)),
              ),
              Positioned(
                left: 18,
                top: 40,
                child: Container(
                  width: 150,
                  height: 8,
                  decoration: BoxDecoration(
                    color: const Color(0x333b1280),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 150 * fill,
                    decoration: BoxDecoration(
                      color: const Color(0xff5a1fc8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 178,
                top: 34,
                child: Text(
                    l.t('${progress.done} из ${progress.total}',
                        '${progress.done} / ${progress.total}'),
                    style: figmaText(13, 18, ink, weight: 700, nunito: true)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BookingBar extends StatelessWidget {
  const _BookingBar({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xfff58a2e),
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 20,
                  top: 14,
                  right: 80,
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: figmaText(16, 19, Colors.white, weight: 500)),
                ),
                Positioned(
                  right: 20,
                  top: 6,
                  child: Text('›', style: figmaText(28, 33, Colors.white)),
                ),
              ],
            ),
          ),
        ),
      );
}

class _HomeStory extends StatelessWidget {
  const _HomeStory({
    required this.width,
    required this.colors,
    required this.image,
    required this.imageSize,
    this.label,
    this.hint,
    this.onTap,
  });

  final double width;
  final List<Color> colors;
  final String image;
  final double imageSize;
  final String? label;
  final String? hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final story = Container(
      width: width,
      height: 104,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
        border: Border.all(color: Colors.white, width: 2.5),
        borderRadius: BorderRadius.circular(22),
      ),
      child: OverflowBox(
        minWidth: 0,
        maxWidth: imageSize,
        minHeight: 0,
        maxHeight: imageSize,
        child: Transform.translate(
          offset: Offset(0, imageSize > 100 ? 2 : 4),
          child: Image.asset(image,
              width: imageSize, height: imageSize, excludeFromSemantics: true),
        ),
      ),
    );
    if (onTap == null) return story;
    return Semantics(
      button: true,
      label: label,
      hint: hint,
      child: GestureDetector(onTap: onTap, child: story),
    );
  }
}

class _HomeCard extends StatelessWidget {
  const _HomeCard({
    super.key,
    required this.label,
    required this.image,
    required this.blob,
    required this.onTap,
  });

  final String label;
  final String image;
  final String blob;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title =
        Text(label, style: figmaText(15, 20, figmaColor(context, figmaInk)));
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 128),
          decoration: BoxDecoration(
            color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
            borderRadius: BorderRadius.circular(26),
            boxShadow: const [
              BoxShadow(
                color: Color(0x122a1060),
                offset: Offset(0, 6),
                blurRadius: 18,
                spreadRadius: -2,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: Stack(
              children: [
                Positioned(
                  right: -24,
                  bottom: -30,
                  child: SvgPicture.asset(blob,
                      width: 96, height: 96, excludeFromSemantics: true),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(14, 14, 14,
                      MediaQuery.textScalerOf(context).scale(16) > 20 ? 72 : 0),
                  child: label.contains(' ')
                      ? title
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: title,
                        ),
                ),
                Positioned(
                  right: 0,
                  bottom: -2,
                  child: Image.asset(image,
                      width: 86,
                      height: 86,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
