import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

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
  });

  final List<BirthdayPackage> packages;
  final VoidCallback onPackages;
  final ValueChanged<BirthdayPackage> onPackage;
  final Widget footer;
  final List<PublicContentBlock> content;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) => FigmaScreen(
        title: AppL10n.of(context).t('Праздники', 'Мерекелер'),
        footer: footer,
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Container(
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
                        image:
                            AssetImage('assets/images/figma_party_popper.png'),
                        width: 160,
                        height: 160,
                        excludeFromSemantics: true),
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
            const SizedBox(height: 18),
            Text(AppL10n.of(context).t('Пакеты', 'Пакеттер'),
                style: figmaText(20, 26, figmaColor(context, figmaInk))),
            const SizedBox(height: 8),
            if (packages.isEmpty)
              Text(
                  AppL10n.of(context).t(
                      'Для филиала пока нет опубликованных пакетов.',
                      'Бұл филиал үшін пакеттер әлі жарияланбаған.'),
                  style: figmaText(16, 22, figmaColor(context, figmaMuted),
                      nunito: true))
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final package in packages) ...[
                      _PackageTile(
                          package: package, onTap: () => onPackage(package)),
                      const SizedBox(width: 12),
                    ],
                  ],
                ),
              ),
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
                    style: figmaText(16, 22, figmaColor(context, figmaMuted),
                        nunito: true)),
              ),
            if (onRequest != null) ...[
              const SizedBox(height: 16),
              TextButton(
                onPressed: onRequest,
                child: Text(
                    AppL10n.of(context).t('Оставить заявку', 'Өтінім қалдыру')),
              ),
            ],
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
      borderRadius: BorderRadius.circular(22),
      border: selected
          ? Border.all(color: const Color(0xff481b94), width: 2)
          : null,
      boxShadow: [
        BoxShadow(
            color: Color(selected ? 0x38481b94 : 0x1a481b94),
            offset: const Offset(0, 8),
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
  });

  final List<BirthdayPackage> packages;
  final VoidCallback onBack;
  final ValueChanged<BirthdayPackage> onDetails;
  final ValueChanged<BirthdayPackage>? onContinue;
  final String? initialId;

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
      footer: selected == null || widget.onContinue == null
          ? null
          : FigmaFooter(
              label: AppL10n.of(context).t('Продолжить с ${selected.name}',
                  '${selected.name} пакетімен жалғастыру'),
              onPressed: () => widget.onContinue!(selected)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        children: [
          for (final package in packages) ...[
            Semantics(
              button: true,
              selected: package.id == id,
              child: GestureDetector(
                onTap: () => setState(() => _selected = package.id),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 150),
                  padding: const EdgeInsets.all(14),
                  decoration: _packageCardDecoration(context, package.id == id),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(package.name,
                                style: figmaText(
                                    18, 24, figmaColor(context, figmaInk))),
                            Text(package.guestLabel,
                                style: figmaText(
                                    14, 20, figmaColor(context, figmaMuted),
                                    weight: 500, nunito: true)),
                            const SizedBox(height: 8),
                            Text(package.priceLabel,
                                style: figmaText(
                                    26,
                                    30,
                                    figmaIsDark(context)
                                        ? figmaDarkHeading
                                        : figmaPurple)),
                            const SizedBox(height: 8),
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
  });

  final BirthdayPackage package;
  final VoidCallback onBack;
  final VoidCallback? onContinue;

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
        bottomNavigationBar: onContinue == null
            ? null
            : FigmaFooter(
                label: 'Узнать о свободной дате', onPressed: onContinue),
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
                          top: 40 + top,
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
                                    child: SvgPicture.asset(
                                        'assets/images/figma_back.svg',
                                        width: 24,
                                        height: 24,
                                        excludeFromSemantics: true)),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 56 + top,
                          left: 56,
                          child: Text(AppL10n.of(context).t('Пакет', 'Пакет'),
                              style: figmaText(22, 28, Colors.white)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(package.name,
                        style: figmaText(
                            24,
                            30,
                            figmaIsDark(context)
                                ? figmaDarkHeading
                                : figmaPurple)),
                    if (package.description.isNotEmpty)
                      Text(package.description,
                          style: figmaText(
                              15, 21, figmaColor(context, figmaMuted),
                              weight: 500, nunito: true)),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: _packageCardDecoration(context, false),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(package.priceLabel,
                              style: figmaText(
                                  26,
                                  32,
                                  figmaIsDark(context)
                                      ? figmaDarkHeading
                                      : figmaPurple)),
                          Text(package.guestLabel,
                              style: figmaText(
                                  15, 21, figmaColor(context, figmaMuted),
                                  weight: 500, nunito: true)),
                        ],
                      ),
                    ),
                    if (package.highlights.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      Text(AppL10n.of(context).t('Что входит', 'Не кіреді'),
                          style:
                              figmaText(20, 26, figmaColor(context, figmaInk))),
                      for (final highlight in package.highlights)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(highlight,
                              style: figmaText(
                                  16, 22, figmaColor(context, figmaInk),
                                  nunito: true)),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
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
