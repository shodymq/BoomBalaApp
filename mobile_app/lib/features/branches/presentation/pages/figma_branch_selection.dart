import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../domain/branch_option.dart';

class FigmaBranchSelection extends StatefulWidget {
  const FigmaBranchSelection({
    super.key,
    required this.branches,
    required this.selectedId,
    required this.onBack,
    required this.onSelect,
    required this.onMap,
    this.loading = false,
    this.error = false,
  });

  final List<BranchOption> branches;
  final String selectedId;
  final VoidCallback onBack;
  final ValueChanged<BranchOption> onSelect;
  final ValueChanged<BranchOption> onMap;
  final bool loading;
  final bool error;

  @override
  State<FigmaBranchSelection> createState() => _FigmaBranchSelectionState();
}

class _FigmaBranchSelectionState extends State<FigmaBranchSelection> {
  String? _chosenId;

  @override
  Widget build(BuildContext context) {
    final preferredId = _chosenId ?? widget.selectedId;
    final chosenId = widget.branches.any((branch) => branch.id == preferredId)
        ? preferredId
        : widget.branches.isEmpty
            ? ''
            : widget.branches.first.id;
    BranchOption? chosen;
    for (final branch in widget.branches) {
      if (branch.id == chosenId) chosen = branch;
    }
    return FigmaScreen(
      boldBack: true,
      title: AppL10n.of(context).t('Выберите парк', 'Парк таңдаңыз'),
      onBack: widget.onBack,
      footer: chosen == null || widget.loading || widget.error
          ? null
          : FigmaFooter(
              label: AppL10n.of(context).t('Выбрать парк', 'Парк таңдау'),
              onPressed: () => widget.onSelect(chosen!),
            ),
      body: widget.loading
          ? const Center(child: CircularProgressIndicator())
          : widget.error || widget.branches.isEmpty
              ? Center(
                  child: Text(
                      AppL10n.of(context).t('Филиалы пока недоступны',
                          'Бөлімшелер әзірге қолжетімсіз'),
                      style: figmaText(20, 26, figmaColor(context, figmaInk))),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    for (final branch in widget.branches) ...[
                      _BranchCard(
                        branch: branch,
                        selected: branch.id == chosenId,
                        onTap: () => setState(() => _chosenId = branch.id),
                      ),
                      if (branch.id == chosenId) ...[
                        const SizedBox(height: 16),
                        _MapCard(onTap: () => widget.onMap(branch)),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ],
                ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  const _BranchCard({
    required this.branch,
    required this.selected,
    required this.onTap,
  });

  final BranchOption branch;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            border: Border.all(
              color:
                  selected ? const Color(0xff8a3cff) : const Color(0xffd9ccf5),
              width: selected ? 2.5 : 1,
            ),
          ),
          decoration: BoxDecoration(
            color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
            borderRadius: BorderRadius.circular(30),
            boxShadow: const [
              BoxShadow(
                color: Color(0x40481b94),
                offset: Offset(0, 10),
                blurRadius: 24,
                spreadRadius: -4,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 188,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xfff1eaff), Color(0xffe3d4ff)],
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Image.asset(
                        'assets/images/figma_branch_entrance.png',
                        width: 196,
                        height: 196,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                      ),
                      if (selected)
                        Positioned(
                          right: 14,
                          top: 14,
                          child: SizedBox(
                            width: 30,
                            height: 30,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SvgPicture.asset(
                                    'assets/images/figma_branch_check.svg'),
                                const Icon(Icons.check,
                                    size: 20, color: Colors.white),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 126),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(branch.name,
                            style: figmaText(
                                24, 30, figmaColor(context, figmaInk))),
                        if (branch.address.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Image.asset(
                                'assets/images/figma_branch_pin.png',
                                width: 36,
                                height: 36,
                                excludeFromSemantics: true,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(branch.address,
                                        style: figmaText(15, 20,
                                            figmaColor(context, figmaInk),
                                            weight: 700, nunito: true)),
                                    if (branch.shortLabel.isNotEmpty &&
                                        branch.shortLabel != branch.name)
                                      Text(branch.shortLabel,
                                          style: figmaText(13, 18,
                                              figmaColor(context, figmaMuted),
                                              weight: 500, nunito: true)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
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

class _MapCard extends StatelessWidget {
  const _MapCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xffe6f7e9), Color(0xffcdefd4)],
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showArt = constraints.maxWidth >= 300;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              if (showArt)
                Positioned(
                  right: -6,
                  top: -10,
                  child: Image.asset(
                    'assets/images/figma_branch_map.png',
                    width: 140,
                    height: 140,
                    excludeFromSemantics: true,
                  ),
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      AppL10n.of(context)
                          .t('Как добраться', 'Қалай жетуге болады'),
                      style: figmaText(20, 24, const Color(0xff14532d))),
                  const SizedBox(height: 6),
                  Text(
                      AppL10n.of(context)
                          .t('Откроется в 2ГИС', '2ГИС ішінде ашылады'),
                      style: figmaText(13, 18, const Color(0xff28643a),
                          weight: 700, nunito: true)),
                  const SizedBox(height: 16),
                  Semantics(
                    button: true,
                    child: GestureDetector(
                      onTap: onTap,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 11),
                        decoration: BoxDecoration(
                          color: figmaIsDark(context)
                              ? figmaDarkSurface
                              : Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                              color: const Color(0xffd9ccf5), width: 1.5),
                        ),
                        child: Text(
                            AppL10n.of(context)
                                .t('Построить маршрут', 'Маршрут құру'),
                            style: figmaText(
                                15,
                                20,
                                figmaIsDark(context)
                                    ? figmaDarkHeading
                                    : figmaPurple)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
