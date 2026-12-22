import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';

const _gold = [Color(0xffffe066), Color(0xffffb300)];
const _purple = [Color(0xff8a3cff), Color(0xff5a1fc8)];

/// One step of the first-steps list (Figma 107:101).
class QuestStep {
  const QuestStep({
    required this.id,
    required this.title,
    required this.titleKk,
    required this.art,
    required this.reward,
    this.done = false,
  });

  final String id;
  final String title;
  final String titleKk;
  final String art;
  final int reward;
  final bool done;
}

BoxDecoration _card(BuildContext context, {double radius = 26}) =>
    BoxDecoration(
      color: figmaSurface(context),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [
        BoxShadow(
            color: Color(0x17481b94),
            offset: Offset(0, 6),
            blurRadius: 16,
            spreadRadius: -2),
      ],
    );

class _Back extends StatelessWidget {
  const _Back(this.onTap);

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Назад',
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 44,
            child: Center(
              child: SvgPicture.asset('assets/images/figma_back_28.svg',
                  width: 24, height: 24, excludeFromSemantics: true),
            ),
          ),
        ),
      );
}

/// First steps list, Figma 107:101.
class FigmaQuestsPage extends StatelessWidget {
  const FigmaQuestsPage({
    super.key,
    required this.steps,
    required this.onBack,
    required this.onStep,
    this.onReward,
  });

  final List<QuestStep> steps;
  final VoidCallback onBack;
  final ValueChanged<QuestStep> onStep;
  final VoidCallback? onReward;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final top = (MediaQuery.paddingOf(context).top - 44).clamp(0.0, 1000.0);
    final done = steps.where((s) => s.done).length;
    final fill = steps.isEmpty ? 0.0 : done / steps.length;
    return Scaffold(
      backgroundColor:
          figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
      body: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.only(top: top),
          child: SizedBox(
            height: 790 + 40.0,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: -top,
                  left: 0,
                  right: 0,
                  height: 282 + top,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: _purple,
                      ),
                      borderRadius:
                          BorderRadius.vertical(bottom: Radius.circular(40)),
                    ),
                  ),
                ),
                Positioned(
                  left: 190,
                  top: 70,
                  child: Container(
                    width: 190,
                    height: 190,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(colors: [
                        Color(0x8cffc21a),
                        Color(0x00ffc21a),
                      ]),
                    ),
                  ),
                ),
                Positioned(
                  left: 224,
                  top: 86,
                  child: Image.asset('assets/images/figma_promo_gift.png',
                      width: 150, height: 150, excludeFromSemantics: true),
                ),
                Positioned(left: 15, top: 39, child: _Back(onBack)),
                Positioned(
                  left: 56,
                  top: 56,
                  child: Text(l.t('Первые шаги', 'Алғашқы қадамдар'),
                      style: figmaText(22, 28, Colors.white)),
                ),
                Positioned(
                  left: 24,
                  top: 104,
                  child: Text(
                      l.t('$done из ${steps.length}',
                          '$done / ${steps.length}'),
                      style: figmaText(32, 38, Colors.white)),
                ),
                Positioned(
                  left: 24,
                  top: 150,
                  child: Text(l.t('шага выполнено', 'қадам орындалды'),
                      style: figmaText(14, 20, const Color(0xd9ffffff),
                          weight: 500, nunito: true)),
                ),
                Positioned(
                  left: 24,
                  top: 196,
                  child: Container(
                    width: 190,
                    height: 12,
                    decoration: BoxDecoration(
                      color: const Color(0x40ffffff),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 190 * fill,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: _gold),
                      ),
                    ),
                  ),
                ),
                for (final entry in steps.asMap().entries)
                  Positioned(
                    left: 24,
                    right: 24,
                    top: 306 + entry.key * 92.0,
                    height: 82,
                    child: _QuestCard(
                        step: entry.value, onTap: () => onStep(entry.value)),
                  ),
                Positioned(
                  left: 24,
                  right: 24,
                  top: 314 + steps.length * 92.0,
                  height: 100,
                  child: Semantics(
                    button: onReward != null,
                    child: GestureDetector(
                      onTap: onReward,
                      child: Container(
                        clipBehavior: Clip.none,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: _gold),
                          boxShadow: const [
                            BoxShadow(
                                color: Color(0x40481b94),
                                offset: Offset(0, 8),
                                blurRadius: 20,
                                spreadRadius: -4),
                          ],
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              right: 20,
                              top: -2,
                              child: Image.asset(
                                  'assets/images/figma_promo_gift.png',
                                  width: 110,
                                  height: 110,
                                  excludeFromSemantics: true),
                            ),
                            Positioned(
                              left: 20,
                              top: 22,
                              child: Text(
                                  l.t('Награда за все шаги',
                                      'Барлық қадам үшін сыйлық'),
                                  style: figmaText(
                                      18, 24, const Color(0xff2a0c63))),
                            ),
                            Positioned(
                              left: 20,
                              top: 56,
                              child: Text(
                                  l.t('Подарок и бонусы',
                                      'Сыйлық пен бонустар'),
                                  style: figmaText(
                                      14, 20, const Color(0xff2a0c63),
                                      weight: 700, nunito: true)),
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
        ),
      ),
    );
  }
}

class _QuestCard extends StatelessWidget {
  const _QuestCard({required this.step, required this.onTap});

  final QuestStep step;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final dark = figmaIsDark(context);
    return Container(
      decoration: _card(context).copyWith(
        border: step.done
            ? Border.all(color: const Color(0xff1f9d55), width: 2)
            : null,
      ),
      child: Stack(
        children: [
          Positioned(
            left: step.done ? 12 : 14,
            top: step.done ? 11 : 13,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: dark ? figmaDarkBackground : const Color(0xfff1eaff),
                borderRadius: BorderRadius.circular(18),
              ),
              padding: const EdgeInsets.all(6),
              child: Image.asset(step.art, excludeFromSemantics: true),
            ),
          ),
          Positioned(
            left: step.done ? 82 : 84,
            top: step.done ? 12 : 14,
            width: 170,
            child: Text(l.t(step.title, step.titleKk),
                style: figmaText(18, 24, figmaColor(context, figmaInk))),
          ),
          Positioned(
            left: step.done ? 82 : 84,
            top: step.done ? 46 : 48,
            child: Container(
              width: 74,
              height: 22,
              decoration: BoxDecoration(
                color: const Color(0xfffff1bf),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 6,
                    top: 2,
                    child: Image.asset(
                        'assets/images/figma_profile_loyalty.png',
                        width: 18,
                        height: 18,
                        excludeFromSemantics: true),
                  ),
                  Positioned(
                    left: 28,
                    top: 2,
                    child: Text('+${step.reward}',
                        style: figmaText(13, 18, const Color(0xff8a5a00),
                            weight: 700, nunito: true)),
                  ),
                ],
              ),
            ),
          ),
          if (step.done)
            Positioned(
              right: 14,
              top: 22,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                    color: Color(0xff1f9d55), shape: BoxShape.circle),
                child: const Icon(Icons.check, size: 22, color: Colors.white),
              ),
            )
          else
            Positioned(
              right: 14,
              top: 22,
              child: Semantics(
                button: true,
                child: GestureDetector(
                  onTap: onTap,
                  child: Container(
                    width: 92,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(19),
                      gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: _purple),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x17481b94),
                            offset: Offset(0, 6),
                            blurRadius: 16,
                            spreadRadius: -2),
                      ],
                    ),
                    child: Text(l.t('Перейти', 'Өту'),
                        style: figmaText(16, 22, Colors.white)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Child introduction, Figma 107:74.
class FigmaChildIntroPage extends StatefulWidget {
  const FigmaChildIntroPage({
    super.key,
    required this.onSkip,
    required this.onContinue,
    this.initialName = '',
    this.initialAge,
  });

  final VoidCallback onSkip;
  final void Function(String name, String? age) onContinue;
  final String initialName;
  final String? initialAge;

  @override
  State<FigmaChildIntroPage> createState() => _FigmaChildIntroPageState();
}

class _FigmaChildIntroPageState extends State<FigmaChildIntroPage> {
  late final TextEditingController _name =
      TextEditingController(text: widget.initialName);
  late String? _age = widget.initialAge;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final dark = figmaIsDark(context);
    final top = (MediaQuery.paddingOf(context).top - 44).clamp(0.0, 1000.0);
    const ages = ['0–2', '3–5', '6–9', '10+'];
    return Scaffold(
      backgroundColor: dark ? figmaDarkBackground : figmaBackground,
      resizeToAvoidBottomInset: true,
      // Lift the footer above the keyboard; a plain bottomNavigationBar stays
      // underneath it and hides the age chips and the button.
      bottomNavigationBar: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: FigmaFooter(
          label: l.t('Продолжить', 'Жалғастыру'),
          onPressed: () => widget.onContinue(_name.text.trim(), _age),
        ),
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.only(top: top),
          child: SizedBox(
            height: 640,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: -top,
                  left: 0,
                  right: 0,
                  height: 300 + top,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: _purple,
                      ),
                      borderRadius:
                          BorderRadius.vertical(bottom: Radius.circular(40)),
                    ),
                  ),
                ),
                Positioned(
                  left: 80,
                  top: 70,
                  child: Image.asset('assets/images/figma_child_bear.png',
                      width: 230, height: 230, excludeFromSemantics: true),
                ),
                Positioned(
                  right: 24,
                  top: 52,
                  child: Semantics(
                    button: true,
                    child: GestureDetector(
                      onTap: widget.onSkip,
                      child: Text(l.t('Пропустить', 'Өткізіп жіберу'),
                          textAlign: TextAlign.right,
                          style: figmaText(14, 20, Colors.white,
                              weight: 700, nunito: true)),
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  top: 334,
                  child: Text(
                      l.t('Как зовут вашего героя?',
                          'Кейіпкеріңіздің аты кім?'),
                      style: figmaText(22, 28,
                          dark ? figmaDarkHeading : const Color(0xff3a1380))),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  top: 378,
                  child: Text(
                      l.t('Мы подскажем цены, праздники и подарки по возрасту.',
                          'Жасына қарай бағалар мен мерекелерді ұсынамыз.'),
                      style: figmaText(14, 20, figmaColor(context, figmaMuted),
                          weight: 500, nunito: true)),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  top: 436,
                  height: 64,
                  child: Container(
                    decoration: BoxDecoration(
                      color: figmaSurface(context),
                      borderRadius: BorderRadius.circular(22),
                      border:
                          Border.all(color: const Color(0xff8a3cff), width: 2),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x40481b94),
                            offset: Offset(0, 8),
                            blurRadius: 20,
                            spreadRadius: -4),
                      ],
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.t('Имя ребёнка', 'Баланың аты'),
                            style: figmaText(
                                12, 16, figmaColor(context, figmaMuted),
                                weight: 600, nunito: true)),
                        SizedBox(
                          height: 24,
                          child: TextField(
                            controller: _name,
                            textCapitalization: TextCapitalization.words,
                            maxLength: 40,
                            style: figmaText(
                                16, 24, figmaColor(context, figmaInk),
                                weight: 500, nunito: true),
                            decoration: const InputDecoration(
                              isCollapsed: true,
                              counterText: '',
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.only(top: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: 24,
                  top: 524,
                  child: Text(l.t('Сколько лет?', 'Жасы нешеде?'),
                      style: figmaText(18, 24, figmaColor(context, figmaInk))),
                ),
                for (final entry in ages.asMap().entries)
                  Positioned(
                    left: 24 + entry.key * 88.0,
                    top: 566,
                    width: 78,
                    height: 48,
                    child: Semantics(
                      button: true,
                      selected: _age == entry.value,
                      child: GestureDetector(
                        onTap: () => setState(() => _age = entry.value),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            color: _age == entry.value
                                ? null
                                : figmaSurface(context),
                            gradient: _age == entry.value
                                ? const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: _purple)
                                : null,
                            boxShadow: [
                              BoxShadow(
                                  color: _age == entry.value
                                      ? const Color(0x40481b94)
                                      : const Color(0x17481b94),
                                  offset:
                                      Offset(0, _age == entry.value ? 8 : 6),
                                  blurRadius: 20,
                                  spreadRadius: _age == entry.value ? -4 : -2),
                            ],
                          ),
                          child: Text(entry.value,
                              style: figmaText(
                                  16,
                                  22,
                                  _age == entry.value
                                      ? Colors.white
                                      : figmaColor(context, figmaInk))),
                        ),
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

/// Mascot result screen, Figma 107:162 (step done) and 107:179 (all done).
class FigmaQuestResultPage extends StatelessWidget {
  const FigmaQuestResultPage({
    super.key,
    required this.scene,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.onPressed,
    this.dots,
  });

  final String scene;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final VoidCallback onPressed;

  /// Progress dots: (done, total). Omitted on the final screen.
  final ({int done, int total})? dots;

  @override
  Widget build(BuildContext context) {
    final top = (MediaQuery.paddingOf(context).top - 44).clamp(0.0, 1000.0);
    return Scaffold(
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xff8f42ff),
                    Color(0xff5a1fc8),
                    Color(0xff2b0d66),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: -65,
            top: top,
            child: Container(
              width: 520,
              height: 520,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  Color(0x73ffb02e),
                  Color(0x00ffb02e),
                ]),
              ),
            ),
          ),
          Positioned(
            left: -40,
            top: 90 + top,
            child: Image.asset(scene,
                width: 470, height: 470, excludeFromSemantics: true),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 500 + top,
            bottom: 0,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.22, 0.4, 1],
                  colors: [
                    Color(0x0036127a),
                    Color(0xeb36127a),
                    Color(0xff2e0f6e),
                    Color(0xff2b0d66),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            top: 552 + top,
            child: Text(title,
                textAlign: TextAlign.center,
                style: figmaText(28, 34, Colors.white)),
          ),
          Positioned(
            left: 24,
            right: 24,
            top: 604 + top,
            child: Text(subtitle,
                textAlign: TextAlign.center,
                style:
                    figmaText(16, 24, Colors.white, weight: 500, nunito: true)),
          ),
          if (dots != null)
            Positioned(
              left: 0,
              right: 0,
              top: 646 + top,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < dots!.total; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Container(
                      width: i < dots!.done ? 26 : 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: i < dots!.done
                            ? const Color(0xffffc21a)
                            : const Color(0x66ffffff),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: FigmaFooter(
              floating: true,
              bottomPadding: 86,
              label: buttonLabel,
              onPressed: onPressed,
            ),
          ),
        ],
      ),
    );
  }
}
