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

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.profileController,
    this.childrenController,
    this.onOpenPrices,
  });

  final ProfileController? profileController;
  final ChildrenController? childrenController;
  final VoidCallback? onOpenPrices;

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
        bottomNavigationBar: const FigmaRootNavigation(current: 'home'),
        body: Builder(
          builder: (context) {
            final name = _profile.profile?.firstName?.trim();
            return Stack(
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
                    padding: EdgeInsets.fromLTRB(16, 52 + top, 16, 24),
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
                                      child: SvgPicture.asset(
                                        'assets/images/figma_home_bell.svg',
                                        width: 24,
                                        height: 24,
                                        excludeFromSemantics: true,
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
                            final cards = [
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
                            ];
                            return Wrap(
                              spacing: columns == 3 ? 11 : 12,
                              runSpacing: 12,
                              children: [
                                for (final card in cards)
                                  SizedBox(width: width, child: card),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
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
