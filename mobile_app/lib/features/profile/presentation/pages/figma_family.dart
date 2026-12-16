import 'package:flutter/material.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../children/domain/child.dart';
import '../../../children/presentation/controllers/children_controller.dart';

class FigmaFamilyPage extends StatelessWidget {
  const FigmaFamilyPage({super.key, required this.controller});

  final ChildrenController controller;

  void _form(BuildContext context, [Child? child]) {
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => FigmaChildForm(controller: controller, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => FigmaScreen(
        title: l.t('Моя семья', 'Менің отбасым'),
        onBack: () => Navigator.of(context).pop(),
        footer: controller.status == ChildrenStatus.success ||
                controller.status == ChildrenStatus.empty
            ? FigmaFooter(
                floating: true,
                label: l.addChild,
                purple: true,
                onPressed: () => _form(context))
            : null,
        body: switch (controller.status) {
          ChildrenStatus.loading =>
            const Center(child: CircularProgressIndicator()),
          ChildrenStatus.error => Center(
              child: TextButton(
                  onPressed: controller.load,
                  child: Text(controller.errorMessage ?? l.childrenLoadError))),
          ChildrenStatus.empty => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
              child: Column(
                children: [
                  Image.asset('assets/images/figma_promo_heart.png',
                      width: 244, height: 238, excludeFromSemantics: true),
                  const SizedBox(height: 29),
                  Text(l.t('Больше радости вместе', 'Бірге көңілдірек'),
                      textAlign: TextAlign.center,
                      style: figmaText(25, 35, figmaColor(context, figmaInk))),
                  const SizedBox(height: 12),
                  Text(
                      l.t('Добавьте профиль ребёнка для семейных визитов и праздников.',
                          'Отбасылық сапарлар мен мерекелер үшін бала профилін қосыңыз.'),
                      textAlign: TextAlign.center,
                      style: figmaText(15, 21, figmaColor(context, figmaMuted),
                          weight: 500, nunito: true)),
                ],
              ),
            ),
          ChildrenStatus.success => ListView(
              padding: const EdgeInsets.all(24),
              children: [
                for (final child in controller.children)
                  FigmaRow(
                    title: child.name,
                    subtitle: _dateLabel(child.birthDate),
                    image: 'assets/images/figma_child_bear.png',
                    onTap: () =>
                        Navigator.of(context).push<void>(MaterialPageRoute(
                      builder: (_) => FigmaChildDetail(
                          controller: controller, childId: child.id),
                    )),
                  ),
              ],
            ),
        },
      ),
    );
  }
}

String _dateLabel(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';

class FigmaChildDetail extends StatelessWidget {
  const FigmaChildDetail(
      {super.key, required this.controller, required this.childId});

  final ChildrenController controller;
  final String childId;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final l = AppL10n.of(context);
          final child =
              controller.children.where((c) => c.id == childId).firstOrNull;
          if (child == null) {
            return FigmaScreen(
                title: l.children,
                onBack: () => Navigator.of(context).pop(),
                body: const SizedBox.shrink());
          }
          void edit() => Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) =>
                    FigmaChildForm(controller: controller, child: child),
              ));
          return FigmaScreen(
            title: l.t('Профиль ребёнка', 'Бала профилі'),
            onBack: () => Navigator.of(context).pop(),
            footer: FigmaFooter(
                floating: true,
                label: l.editChild,
                purple: true,
                onPressed: edit),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              children: [
                Image.asset('assets/images/figma_child_bear.png',
                    height: 150, excludeFromSemantics: true),
                const SizedBox(height: 17),
                Text(child.name,
                    textAlign: TextAlign.center,
                    style: figmaText(30, 36,
                        figmaIsDark(context) ? figmaDarkHeading : figmaPurple)),
                const SizedBox(height: 8),
                Text(_dateLabel(child.birthDate),
                    textAlign: TextAlign.center,
                    style: figmaText(15, 21, figmaColor(context, figmaMuted),
                        weight: 500, nunito: true)),
                const SizedBox(height: 38),
                FigmaRow(
                  title: l.t('День рождения', 'Туған күн'),
                  subtitle:
                      l.t('Запланируйте праздник', 'Мерекені жоспарлаңыз'),
                  image: 'assets/images/figma_child_date.png',
                  imageAtEnd: true,
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.birthdays),
                ),
                FigmaRow(
                    title: l.t('Данные ребёнка', 'Бала деректері'),
                    subtitle: l.t('Имя и дата рождения', 'Аты және туған күні'),
                    onTap: edit),
              ],
            ),
          );
        },
      );
}

class FigmaChildForm extends StatefulWidget {
  const FigmaChildForm({super.key, required this.controller, this.child});

  final ChildrenController controller;
  final Child? child;

  @override
  State<FigmaChildForm> createState() => _FigmaChildFormState();
}

class _FigmaChildFormState extends State<FigmaChildForm> {
  late final _name = TextEditingController(text: widget.child?.name);
  late DateTime? _date = widget.child?.birthDate;
  late ChildGender _gender = widget.child?.gender ?? ChildGender.unspecified;
  bool _consent = false;
  bool _submitted = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate(AppL10n l) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime(now.year - 3),
      firstDate: DateTime(1900),
      lastDate: DateUtils.dateOnly(now),
      helpText: l.datePickerHelpText,
      cancelText: l.datePickerCancel,
      confirmText: l.datePickerConfirm,
      builder: (context, child) {
        final dark = figmaIsDark(context);
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
                  primary: figmaPurple,
                  surface: figmaSurface(context),
                  onSurface: figmaColor(context, figmaInk),
                ),
            datePickerTheme: DatePickerThemeData(
              backgroundColor: figmaSurface(context),
              surfaceTintColor: Colors.transparent,
              headerBackgroundColor: figmaPurple,
              headerForegroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24)),
              headerHelpStyle: figmaText(14, 20, Colors.white, nunito: true),
              headerHeadlineStyle: figmaText(28, 34, Colors.white),
              dayStyle: figmaText(16, 22, figmaColor(context, figmaInk),
                  weight: 500, nunito: true),
              yearStyle: figmaText(16, 22, figmaColor(context, figmaInk),
                  weight: 500, nunito: true),
              dayForegroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Colors.white
                      : dark
                          ? figmaDarkHeading
                          : figmaInk),
              dayBackgroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? figmaPurple
                      : Colors.transparent),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                  foregroundColor: dark ? figmaDarkHeading : figmaPurple),
            ),
          ),
          child: child!,
        );
      },
    );
    if (date != null && mounted) setState(() => _date = date);
  }

  Future<void> _submit() async {
    setState(() => _submitted = true);
    final name = _name.text.trim();
    if (name.isEmpty ||
        name.length > 100 ||
        _date == null ||
        (widget.child == null && !_consent)) {
      return;
    }
    final success = widget.child == null
        ? await widget.controller.addChild(
            name: name,
            birthDate: _date!,
            gender: _gender,
            childConsentVersion: AppEnvironment.childConsentVersion)
        : await widget.controller.editChild(
            childId: widget.child!.id,
            name: name,
            birthDate: _date!,
            gender: _gender);
    if (success && mounted) Navigator.of(context).pop();
  }

  Future<void> _delete(AppL10n l) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: figmaSurface(context),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: Text(l.confirmDeleteChild,
            style: figmaText(20, 26, figmaColor(context, figmaInk))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(l.cancel,
                  style: figmaText(16, 22, figmaColor(context, figmaMuted)))),
          TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(l.delete,
                  style: figmaText(16, 22, const Color(0xffbd2860)))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final deleted = await widget.controller.deleteChild(widget.child!.id);
    if (deleted && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final editing = widget.child != null;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) => FigmaScreen(
        title: editing ? l.t('Данные ребёнка', 'Бала деректері') : l.addChild,
        onBack: () => Navigator.of(context).pop(),
        footer: keyboard == 0
            ? FigmaFooter(
                floating: true,
                label: editing ? l.save : l.addChild,
                purple: true,
                onPressed: widget.controller.isSaving ? null : _submit)
            : null,
        body: ListView(
          padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
          children: [
            Image.asset('assets/images/figma_child_bear.png',
                height: 126, excludeFromSemantics: true),
            const SizedBox(height: 12),
            Text(l.childName,
                style: figmaText(14, 20, figmaColor(context, figmaInk),
                    weight: 600, nunito: true)),
            const SizedBox(height: 4),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              style: figmaText(16, 24, figmaColor(context, figmaInk),
                  weight: 500, nunito: true),
              onChanged: (_) => setState(() {}),
              decoration: figmaFieldDecoration(
                context,
                hint: l.t('Например, Амина', 'Мысалы, Амина'),
                highlighted: true,
                error: _submitted && _name.text.trim().isEmpty
                    ? l.childNameRequired
                    : _submitted && _name.text.trim().length > 100
                        ? l.childNameTooLong
                        : null,
              ),
            ),
            const SizedBox(height: 16),
            Text(l.childBirthDate,
                style: figmaText(14, 20, figmaColor(context, figmaInk),
                    weight: 600, nunito: true)),
            const SizedBox(height: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _pickDate(l),
              child: InputDecorator(
                decoration: figmaFieldDecoration(context,
                    hint: 'ДД.ММ.ГГГГ',
                    error: _submitted && _date == null
                        ? l.childBirthDateRequired
                        : null),
                child: Text(_date == null ? 'ДД.ММ.ГГГГ' : _dateLabel(_date!),
                    style: figmaText(
                        16,
                        24,
                        figmaColor(
                            context, _date == null ? figmaMuted : figmaInk),
                        weight: 500,
                        nunito: true)),
              ),
            ),
            const SizedBox(height: 24),
            if (!editing) ...[
              Text(
                  l.t('Данные используются для семейного профиля.',
                      'Деректер отбасы профилі үшін пайдаланылады.'),
                  style: figmaText(15, 21, figmaColor(context, figmaMuted),
                      weight: 500, nunito: true)),
              const SizedBox(height: 12),
            ],
            Text(l.t('Пол · необязательно', 'Жынысы · міндетті емес'),
                style: figmaText(14, 20, figmaColor(context, figmaInk),
                    weight: 600, nunito: true)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final option in [
                  (ChildGender.unspecified, l.t('Не указан', 'Көрсетілмеген')),
                  (ChildGender.male, l.genderBoy),
                  (ChildGender.female, l.genderGirl),
                ])
                  ChoiceChip(
                    label: Text(option.$2,
                        style: figmaText(
                            14,
                            20,
                            _gender == option.$1
                                ? Colors.white
                                : figmaColor(context, figmaInk),
                            weight: 600,
                            nunito: true)),
                    selected: _gender == option.$1,
                    showCheckmark: false,
                    selectedColor: figmaPurple,
                    backgroundColor: figmaSurface(context),
                    side: BorderSide(
                        color: _gender == option.$1
                            ? figmaPurple
                            : const Color(0xffd9ccf5)),
                    onSelected: (_) => setState(() => _gender = option.$1),
                  ),
              ],
            ),
            if (!editing)
              InkWell(
                key: const ValueKey('guardian-consent'),
                onTap: () => setState(() => _consent = !_consent),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: _consent,
                        activeColor: figmaPurple,
                        side: const BorderSide(
                            color: Color(0xff8a3cff), width: 2),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5)),
                        onChanged: (value) =>
                            setState(() => _consent = value ?? false),
                      ),
                      Expanded(
                          child: Text(
                              l.t(
                                'Я родитель или законный представитель ребёнка и даю согласие на обработку данных ребёнка (имя, дата рождения; пол — по желанию)',
                                'Мен баланың ата-анасымын немесе заңды өкілімін және баланың деректерін (аты, туған күні; жынысы — қалауым бойынша) өңдеуге келісім беремін',
                              ),
                              style: figmaText(
                                  14, 20, figmaColor(context, figmaInk),
                                  weight: 400, nunito: true))),
                    ],
                  ),
                ),
              ),
            if (_submitted && !editing && !_consent)
              Text(
                  l.t('Подтвердите согласие, чтобы добавить ребёнка.',
                      'Баланы қосу үшін келісімді растаңыз.'),
                  style: const TextStyle(color: Colors.red)),
            if (widget.controller.formError != null)
              Text(widget.controller.formError!,
                  style: const TextStyle(color: Colors.red)),
            if (editing)
              TextButton(
                  onPressed:
                      widget.controller.isSaving ? null : () => _delete(l),
                  child: Text(l.delete,
                      style: const TextStyle(color: Colors.red))),
            if (widget.controller.deleteErrorMessage != null)
              Text(widget.controller.deleteErrorMessage!,
                  style: const TextStyle(color: Colors.red)),
            if (keyboard != 0)
              TextButton(
                  onPressed: widget.controller.isSaving ? null : _submit,
                  child: Text(editing ? l.save : l.addChild,
                      style: figmaText(
                          16,
                          22,
                          figmaIsDark(context)
                              ? figmaDarkHeading
                              : figmaPurple))),
          ],
        ),
      ),
    );
  }
}

InputDecoration figmaFieldDecoration(BuildContext context,
        {required String hint, String? error, bool highlighted = false}) =>
    InputDecoration(
      hintText: hint,
      errorText: error,
      filled: true,
      fillColor: figmaSurface(context),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: figmaText(16, 24, figmaColor(context, figmaMuted),
          weight: 500, nunito: true),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
              color: highlighted ? figmaPurple : const Color(0xffd9ccf5),
              width: highlighted ? 2 : 1.5)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: figmaPurple, width: 2)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    );
