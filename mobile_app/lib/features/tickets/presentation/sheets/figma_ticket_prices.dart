import 'package:flutter/material.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../domain/branch_ticket_config.dart';

class FigmaTicketPrices extends StatefulWidget {
  const FigmaTicketPrices({
    super.key,
    required this.config,
    required this.onBack,
    required this.onConditions,
    this.loading = false,
    this.error = false,
    this.rules = const [],
    this.passTitle,
    this.passSubtitle,
    this.passNote,
    this.onPass,
  });

  final BranchTicketConfig? config;
  final VoidCallback onBack;
  final VoidCallback? onConditions;
  final bool loading;
  final bool error;
  final List<String> rules;

  /// Optional season-pass row (Figma 24:494); shown only when provided.
  final String? passTitle;
  final String? passSubtitle;
  final String? passNote;
  final VoidCallback? onPass;

  @override
  State<FigmaTicketPrices> createState() => _FigmaTicketPricesState();
}

class _FigmaTicketPricesState extends State<FigmaTicketPrices> {
  bool _weekend = false;

  bool _hasDay(TicketConfigItem item, String day) => item.badgeLabels.any(
        (label) => label.trim().toLowerCase() == day,
      );

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final items = widget.config?.items ?? const <TicketConfigItem>[];
    final hasDays = items.any((item) => _hasDay(item, 'будни')) &&
        items.any((item) => _hasDay(item, 'выходные'));
    final visible = hasDays
        ? items.where((item) => !_hasDay(item, _weekend ? 'будни' : 'выходные'))
        : items;
    return FigmaScreen(
      titleTop: 57,
      title: l.t('Входные билеты', 'Кіру билеттері'),
      onBack: widget.onBack,
      footer: widget.onConditions == null
          ? null
          : FigmaFooter(
              floating: true,
              label: l.t('Открыть условия', 'Шарттарды ашу'),
              onPressed: widget.onConditions,
              purple: true),
      body: widget.loading
          ? const Center(child: CircularProgressIndicator())
          : widget.error
              ? Center(
                  child: Text(
                      l.t('Не удалось загрузить цены.',
                          'Бағаларды жүктеу мүмкін болмады.'),
                      style: figmaText(18, 24, figmaColor(context, figmaInk))),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
                  children: [
                    SizedBox(
                      height: 107,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            top: 27,
                            left: 0,
                            right: 128,
                            child: Text(l.t('Время играть!', 'Ойнайтын уақыт!'),
                                style: figmaText(
                                    24, 30, figmaColor(context, figmaInk))),
                          ),
                          const Positioned(
                            top: 0,
                            right: 8,
                            child: Image(
                              image: AssetImage(
                                  'assets/images/figma_price_ticket.png'),
                              width: 124,
                              height: 111,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (hasDays) ...[
                      const SizedBox(height: 0),
                      Row(
                        children: [
                          for (final weekend in [false, true]) ...[
                            if (weekend) const SizedBox(width: 10),
                            Expanded(
                              child: _DayChoice(
                                label: weekend
                                    ? l.t('Выходные', 'Демалыс күндері')
                                    : l.t('Будни', 'Жұмыс күндері'),
                                selected: _weekend == weekend,
                                onTap: () => setState(() => _weekend = weekend),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    if (items.isEmpty)
                      Text(
                          l.t('Для этого филиала цены пока не опубликованы.',
                              'Бұл филиал үшін бағалар әлі жарияланбаған.'),
                          style: figmaText(
                              16, 22, figmaColor(context, figmaMuted),
                              nunito: true)),
                    for (final item in visible)
                      Container(
                        constraints: const BoxConstraints(minHeight: 66),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                                color: figmaIsDark(context)
                                    ? figmaDarkSurface
                                    : const Color(0xffe4e4e7)),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(item.title,
                                      style: figmaText(
                                          16, 22, figmaColor(context, figmaInk),
                                          nunito: true)),
                                  if (item.description.isNotEmpty)
                                    Text(item.description,
                                        style: figmaText(14, 20,
                                            figmaColor(context, figmaMuted),
                                            weight: 500, nunito: true)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                                item.priceTenge == 0
                                    ? l.t('Бесплатно', 'Тегін')
                                    : '${item.priceTenge.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} ₸',
                                style: figmaText(
                                    18, 24, figmaColor(context, figmaInk))),
                          ],
                        ),
                      ),
                    if (widget.passTitle != null) ...[
                      const SizedBox(height: 24),
                      FigmaRow(
                          title: widget.passTitle!,
                          subtitle: widget.passSubtitle,
                          image: 'assets/images/figma_ticket_pass.png',
                          onTap: widget.onPass),
                      if (widget.passNote != null)
                        Text(widget.passNote!,
                            style: figmaText(
                                15, 21, figmaColor(context, figmaMuted),
                                weight: 500, nunito: true)),
                    ],
                    for (final note in widget.config?.notes ?? const <String>[])
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(note,
                            style: figmaText(
                                15, 21, figmaColor(context, figmaMuted),
                                weight: 500, nunito: true)),
                      ),
                    for (final rule in widget.rules)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Text(rule,
                            style: figmaText(
                                15, 21, figmaColor(context, figmaMuted),
                                weight: 500, nunito: true)),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      l.t('Билеты покупаются в центре на кассе. Онлайн-оплата пока недоступна.',
                          'Билеттер орталықтағы кассада сатылады. Онлайн төлем әзірге қолжетімсіз.'),
                      style: figmaText(15, 21, figmaColor(context, figmaMuted),
                          weight: 500, nunito: true),
                    ),
                  ],
                ),
    );
  }
}

class _DayChoice extends StatelessWidget {
  const _DayChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? null
                  : figmaIsDark(context)
                      ? figmaDarkSurface
                      : Colors.white,
              gradient: selected
                  ? const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xff6a35c8), Color(0xff481b94)],
                    )
                  : null,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: selected
                      ? const Color(0x4d481b94)
                      : const Color(0x14481b94),
                  offset: const Offset(0, 6),
                  blurRadius: 14,
                  spreadRadius: -2,
                ),
              ],
            ),
            child: Text(label,
                style: figmaText(14, 20,
                    selected ? Colors.white : figmaColor(context, figmaInk),
                    nunito: true)),
          ),
        ),
      );
}
