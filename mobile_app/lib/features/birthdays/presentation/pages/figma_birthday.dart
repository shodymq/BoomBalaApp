import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../content/domain/public_content_block.dart';
import '../../domain/birthday_package.dart';

String? birthdayArtwork(String name) => switch (name.trim().toUpperCase()) {
      'HAPPY' || 'HAPPY PARTY' => 'assets/images/figma_party_happy.png',
      'STAR' || 'STAR PARTY' => 'assets/images/figma_party_star.png',
      'BOOM BALA' || 'BOOM BALA PARTY' => 'assets/images/figma_party_boom.png',
      _ => null,
    };

class FigmaBirthdayOverview extends StatelessWidget {
  const FigmaBirthdayOverview({
    super.key,
    required this.packages,
    required this.onPackages,
    required this.onPackage,
    required this.footer,
    this.content = const [],
    this.onRequest,
    this.rooms,
  });

  final List<BirthdayPackage> packages;
  final VoidCallback onPackages;
  final ValueChanged<BirthdayPackage> onPackage;
  final Widget footer;
  final List<PublicContentBlock> content;
  final VoidCallback? onRequest;
  final Widget? rooms;

  @override
  Widget build(BuildContext context) => FigmaScreen(
        titleTop: 54,
        title: AppL10n.of(context).t('Праздники', 'Мерекелер'),
        footer: footer,
        body: ListView(
          padding: const EdgeInsets.only(top: 16, bottom: 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                height: 160,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(28),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xff3a1380), Color(0xffd9541a)],
                  ),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x4d3a1380),
                        offset: Offset(0, 8),
                        blurRadius: 22,
                        spreadRadius: -4),
                  ],
                ),
                child: Stack(
                  children: [
                    const Positioned(
                      right: 0,
                      top: 6,
                      child: Image(
                          image: AssetImage(
                              'assets/images/figma_party_popper.png'),
                          width: 160,
                          height: 160,
                          excludeFromSemantics: true),
                    ),
                    Positioned(
                      left: 20,
                      top: 112,
                      child: Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: const Color(0xffffc83d),
                            borderRadius: BorderRadius.circular(13)),
                        child: Text(
                            AppL10n.of(context)
                                .t('−30% в будни', '−30% жұмыс күндері'),
                            style: figmaText(12, 16, const Color(0xff3a1380))),
                      ),
                    ),
                    Positioned(
                      top: 20,
                      left: 20,
                      right: 140,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.topLeft,
                        child: Text(
                          AppL10n.of(context).t('Твой день.\nТвой BOOM!',
                              'Сенің күнің.\nСенің BOOM!'),
                          style: figmaText(26, 31, Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  Text(AppL10n.of(context).t('Пакеты', 'Пакеттер'),
                      style: figmaText(20, 26, figmaColor(context, figmaInk))),
                  const SizedBox(height: 10),
                  if (packages.isEmpty)
                    Text(
                        AppL10n.of(context).t(
                            'Для филиала пока нет опубликованных пакетов.',
                            'Бұл филиал үшін пакеттер әлі жарияланбаған.'),
                        style: figmaText(
                            16, 22, figmaColor(context, figmaMuted),
                            nunito: true))
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      child: Row(
                        children: [
                          for (final package in packages) ...[
                            _PackageTile(
                                package: package,
                                onTap: () => onPackage(package)),
                            const SizedBox(width: 12),
                          ],
                        ],
                      ),
                    ),
                  if (rooms != null) ...[
                    const SizedBox(height: 18),
                    rooms!,
                  ],
                  if (packages.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    _BirthdayAction(
                        label: AppL10n.of(context)
                            .t('Сравнить пакеты', 'Пакеттерді салыстыру'),
                        onTap: onPackages),
                  ],
                  for (final block in content)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text('${block.title}\n${block.body}',
                          style: figmaText(
                              16, 22, figmaColor(context, figmaMuted),
                              nunito: true)),
                    ),
                  if (onRequest != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      button: true,
                      child: GestureDetector(
                        onTap: onRequest,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                              AppL10n.of(context)
                                  .t('Оставить заявку', 'Өтінім қалдыру'),
                              textAlign: TextAlign.center,
                              style: figmaText(
                                  16, 22, figmaColor(context, figmaMuted),
                                  nunito: true)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
}

class _PackageTile extends StatelessWidget {
  const _PackageTile({required this.package, required this.onTap});

  final BirthdayPackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final art = birthdayArtwork(package.name);
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 106,
          constraints: const BoxConstraints(minHeight: 138),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          decoration: _packageCardDecoration(context, false),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (art != null)
                Image.asset(art,
                    width: 80, height: 80, excludeFromSemantics: true),
              Text(
                  birthdayArtwork(package.name) == null
                      ? package.name
                      : package.name.replaceAll(' PARTY', ''),
                  textAlign: TextAlign.center,
                  style: figmaText(12, 16, figmaColor(context, figmaMuted),
                      weight: 700, nunito: true)),
              Text(package.priceLabel,
                  textAlign: TextAlign.center,
                  style: figmaText(16, 22,
                      figmaIsDark(context) ? figmaDarkHeading : figmaPurple)),
            ],
          ),
        ),
      ),
    );
  }
}

BoxDecoration _packageCardDecoration(BuildContext context, bool selected) =>
    BoxDecoration(
      color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: selected
          ? Border.all(color: const Color(0xff481b94), width: 2)
          : null,
      boxShadow: [
        BoxShadow(
            color: Color(selected ? 0x38481b94 : 0x1a481b94),
            offset: Offset(0, selected ? 10 : 8),
            blurRadius: 24,
            spreadRadius: -4),
      ],
    );

class FigmaBirthdayPackages extends StatefulWidget {
  const FigmaBirthdayPackages({
    super.key,
    required this.packages,
    required this.onBack,
    required this.onDetails,
    required this.onContinue,
    this.initialId,
    this.headerBottom,
    this.displayPrice,
    this.priceNote,
  });

  final List<BirthdayPackage> packages;
  final VoidCallback onBack;
  final ValueChanged<BirthdayPackage> onDetails;
  final ValueChanged<BirthdayPackage>? onContinue;
  final String? initialId;
  final Widget? headerBottom;
  final String Function(BirthdayPackage)? displayPrice;
  final String? priceNote;

  @override
  State<FigmaBirthdayPackages> createState() => _FigmaBirthdayPackagesState();
}

class _FigmaBirthdayPackagesState extends State<FigmaBirthdayPackages> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final packages = widget.packages;
    final id = _selected ??
        widget.initialId ??
        (packages.isEmpty ? null : packages.first.id);
    final selected = packages.where((p) => p.id == id).firstOrNull;
    return FigmaScreen(
      title: AppL10n.of(context).t('Выберите пакет', 'Пакетті таңдаңыз'),
      onBack: widget.onBack,
      headerBottom: widget.headerBottom,
      footer: selected == null || widget.onContinue == null
          ? null
          : FigmaFooter(
              floating: true,
              label: AppL10n.of(context).t(
                  'Продолжить ${selected.name.toUpperCase().startsWith('STAR') ? 'со' : 'с'} ${selected.name.replaceAll(' PARTY', '')}',
                  '${selected.name} пакетімен жалғастыру'),
              onPressed: () => widget.onContinue!(selected)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            24, widget.headerBottom == null ? 24 : 17, 24, 24),
        children: [
          for (final package in packages) ...[
            Semantics(
              button: true,
              selected: package.id == id,
              child: GestureDetector(
                onTap: () => setState(() => _selected = package.id),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 150),
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
                  decoration: _packageCardDecoration(context, package.id == id),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.start,
                          children: [
                            Text(package.name,
                                style: figmaText(
                                    18, 24, figmaColor(context, figmaInk))),
                            const SizedBox(height: 7),
                            Text(package.guestLabel,
                                style: figmaText(
                                    14, 20, figmaColor(context, figmaMuted),
                                    weight: 500, nunito: true)),
                            const SizedBox(height: 11),
                            Text(
                                widget.displayPrice?.call(package) ??
                                    package.priceLabel,
                                style: figmaText(
                                    26,
                                    30,
                                    figmaIsDark(context)
                                        ? figmaDarkHeading
                                        : figmaPurple)),
                            const SizedBox(height: 11),
                            GestureDetector(
                              onTap: () => widget.onDetails(package),
                              child: Text(
                                  AppL10n.of(context)
                                      .t('Что входит', 'Не кіреді'),
                                  style: figmaText(
                                      14,
                                      20,
                                      figmaIsDark(context)
                                          ? figmaDarkHeading
                                          : figmaPurple,
                                      nunito: true)),
                            ),
                          ],
                        ),
                      ),
                      if (birthdayArtwork(package.name) case final art?)
                        Image.asset(art,
                            width: 100,
                            height: 106,
                            fit: BoxFit.contain,
                            excludeFromSemantics: true),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (packages.isNotEmpty && widget.priceNote != null)
            Text(widget.priceNote!,
                style: figmaText(14, 20, figmaColor(context, figmaMuted),
                    weight: 500, nunito: true)),
          if (packages.isEmpty)
            Text(
                AppL10n.of(context).t('Пакеты пока не опубликованы.',
                    'Пакеттер әлі жарияланбаған.'),
                style: figmaText(16, 22, figmaColor(context, figmaMuted))),
        ],
      ),
    );
  }
}

class FigmaBirthdayDetail extends StatelessWidget {
  const FigmaBirthdayDetail({
    super.key,
    required this.package,
    required this.onBack,
    this.onContinue,
    this.rooms,
  });

  final BirthdayPackage package;
  final VoidCallback onBack;
  final VoidCallback? onContinue;
  final Widget? rooms;

  @override
  Widget build(BuildContext context) {
    final art = birthdayArtwork(package.name);
    final colors = switch (art) {
      'assets/images/figma_party_happy.png' => const [
          Color(0xffffb43c),
          Color(0xffff7a1a)
        ],
      'assets/images/figma_party_star.png' => const [
          Color(0xff8a3cff),
          Color(0xff5a1fc8)
        ],
      _ => const [Color(0xff2f0f70), Color(0xffd9541a)],
    };
    final top =
        (MediaQuery.paddingOf(context).top - 44).clamp(0.0, double.infinity);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor:
            figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
        body: SingleChildScrollView(
          child: Column(
            children: [
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(40)),
                  child: Container(
                    width: double.infinity,
                    height: art == null ? 118 + top : 320 + top,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: colors),
                    ),
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        if (art != null)
                          Image.asset(art,
                              width: 240,
                              height: 240,
                              excludeFromSemantics: true),
                        Positioned(
                          top: 44 + top,
                          left: 8,
                          child: Semantics(
                            button: true,
                            label: 'Назад',
                            child: GestureDetector(
                              onTap: onBack,
                              child: SizedBox(
                                width: 40,
                                height: 44,
                                child: Center(
                                    child: ExcludeSemantics(
                                  child: SvgPicture.asset(
                                      'assets/images/figma_back_bold.svg',
                                      width: 24,
                                      height: 24),
                                )),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 56 + top,
                          left: 56,
                          child: Text(AppL10n.of(context).t('Пакет', 'Пакет'),
                              style:
                                  figmaText(22, 28, Colors.white, weight: 600)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (package.isFeatured)
                Transform.translate(
                  offset: const Offset(0, -4),
                  child: Container(
                    width: 176,
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xffffe066), Color(0xffffb300)],
                      ),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0xffb86a00), offset: Offset(0, 2)),
                      ],
                    ),
                    child: Text(
                      AppL10n.of(context)
                          .t('ОПТИМАЛЬНЫЙ ВЫБОР', 'ОҢТАЙЛЫ ТАҢДАУ'),
                      style: figmaText(12, 16, figmaPurple),
                    ),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    24, package.isFeatured ? 10 : 32, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(package.name,
                        style: figmaText(
                            30,
                            36,
                            figmaIsDark(context)
                                ? figmaDarkHeading
                                : switch (art) {
                                    'assets/images/figma_party_happy.png' =>
                                      const Color(0xffa8430a),
                                    'assets/images/figma_party_boom.png' =>
                                      const Color(0xff3a1380),
                                    _ => figmaPurple,
                                  })),
                    if (package.description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(package.description,
                          style: figmaText(
                              14, 20, figmaColor(context, figmaMuted),
                              weight: 600, nunito: true)),
                    ],
                    const SizedBox(height: 18),
                    if (package.guestLabel.isNotEmpty ||
                        package.stats.isNotEmpty) ...[
                      _PackageStats(package: package),
                      const SizedBox(height: 12),
                    ],
                    Container(
                      width: double.infinity,
                      height: 88,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      decoration: _packageCardDecoration(context, false),
                      child: _PackagePrice(package: package),
                    ),
                    if (rooms != null) ...[
                      const SizedBox(height: 20),
                      rooms!,
                    ],
                    if (package.highlights.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(AppL10n.of(context).t('Что входит', 'Не кіреді'),
                          style:
                              figmaText(22, 28, figmaColor(context, figmaInk))),
                      const SizedBox(height: 12),
                      LayoutBuilder(builder: (context, constraints) {
                        final width = (constraints.maxWidth - 16) / 3;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 12,
                          children: [
                            for (final highlight in package.highlights)
                              _HighlightTile(label: highlight, width: width),
                          ],
                        );
                      }),
                    ],
                  ],
                ),
              ),
              if (onContinue != null)
                FigmaFooter(
                  label: AppL10n.of(context)
                      .t('Узнать о свободной дате', 'Бос күнді білу'),
                  onPressed: onContinue,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PackagePrice extends StatelessWidget {
  const _PackagePrice({required this.package});

  final BirthdayPackage package;

  @override
  Widget build(BuildContext context) {
    final details = package.priceDetails;
    final price = Text(package.priceLabel,
        style: figmaText(
            32, 38, figmaIsDark(context) ? figmaDarkHeading : figmaPurple));
    if (details == null) return price;

    final muted = figmaColor(context, figmaMuted);
    final l10n = AppL10n.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(fit: BoxFit.scaleDown, child: price),
              Text(
                  l10n.t('будни −${details.discountPercent}%',
                      'жұмыс күндері −${details.discountPercent}%'),
                  style: figmaText(13, 18, muted, weight: 700, nunito: true)),
            ],
          ),
        ),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(details.weekend,
                style: figmaText(14, 20, muted, weight: 700, nunito: true)),
            Text(l10n.t('выходные', 'демалыс күндері'),
                style: figmaText(12, 16, muted, weight: 500, nunito: true)),
            Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xfffff1bf),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Text(details.savings,
                  style: figmaText(12, 16, const Color(0xff8a5a00),
                      weight: 700, nunito: true)),
            ),
          ],
        ),
      ],
    );
  }
}

class _PackageStats extends StatelessWidget {
  const _PackageStats({required this.package});

  final BirthdayPackage package;

  @override
  Widget build(BuildContext context) {
    final parts = package.guestLabel.split(' · ');
    if (package.stats.isNotEmpty) {
      return Row(
        children: [
          for (final stat in package.stats) ...[
            if (stat != package.stats.first) const SizedBox(width: 12),
            Expanded(
              child: Container(
                height: 66,
                alignment: Alignment.center,
                decoration: _packageCardDecoration(context, false),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(stat.value,
                        textAlign: TextAlign.center,
                        style: figmaText(
                            22,
                            28,
                            figmaIsDark(context)
                                ? figmaDarkHeading
                                : figmaPurple)),
                    Text(AppL10n.of(context).t(stat.label, stat.labelKk),
                        textAlign: TextAlign.center,
                        style: figmaText(
                            12, 16, figmaColor(context, figmaMuted),
                            nunito: true)),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }
    if (parts.length < 2) {
      return Text(package.guestLabel,
          style: figmaText(14, 20, figmaColor(context, figmaMuted),
              weight: 500, nunito: true));
    }
    final first = RegExp(r'^(\d+)\s+(.+)$').firstMatch(parts.first);
    return Row(
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: 66,
              alignment: Alignment.center,
              decoration: _packageCardDecoration(context, false),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(i == 0 && first != null ? first.group(1)! : parts[i],
                      textAlign: TextAlign.center,
                      style: figmaText(
                          22,
                          28,
                          figmaIsDark(context)
                              ? figmaDarkHeading
                              : figmaPurple)),
                  if (i == 0 && first != null)
                    Text(first.group(2)!,
                        style: figmaText(
                            12, 16, figmaColor(context, figmaMuted),
                            nunito: true)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _HighlightTile extends StatelessWidget {
  const _HighlightTile({required this.label, required this.width});

  final String label;
  final double width;

  @override
  Widget build(BuildContext context) {
    final image = switch (label.toLowerCase()) {
      'анимация' => 'assets/images/figma_party_popper.png',
      'поздравление' => 'assets/images/figma_party_cake.png',
      'шоу' || '2 шоу' || '2 wow-шоу' => 'assets/images/figma_party_bolt.png',
      'шарики' => 'assets/images/figma_party_balloons.png',
      'комната 4 ч' => 'assets/images/figma_room_roblox.png',
      'челлендж' => 'assets/images/figma_party_trophy.png',
      'welcome' => 'assets/images/figma_party_wave.png',
      'мастер-класс' => 'assets/images/figma_party_palette.png',
      'финал и пиньята' => 'assets/images/figma_party_gift.png',
      'приглашение' => 'assets/images/figma_party_envelope.png',
      _ => null,
    };
    return Container(
      width: width,
      constraints: const BoxConstraints(minHeight: 108),
      padding: const EdgeInsets.all(6),
      decoration: _packageCardDecoration(context, false),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (image != null)
            Image.asset(image,
                width: 56, height: 56, excludeFromSemantics: true),
          const SizedBox(height: 4),
          Text(label,
              textAlign: TextAlign.center,
              style: figmaText(12, 16, figmaColor(context, figmaInk),
                  weight: 700, nunito: true)),
        ],
      ),
    );
  }
}

class _BirthdayAction extends StatelessWidget {
  const _BirthdayAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xffffe066), Color(0xffffb300)]),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x59ffb300),
                    offset: Offset(0, 16),
                    blurRadius: 24,
                    spreadRadius: -4),
                BoxShadow(color: Color(0xffb86a00), offset: Offset(0, 6)),
              ],
            ),
            child: Text(label, style: figmaText(18, 24, figmaPurple)),
          ),
        ),
      );
}
