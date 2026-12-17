import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../birthdays/domain/birthday_package.dart';
import '../../../birthdays/presentation/pages/figma_birthday.dart'
    show birthdayArtwork;
import '../../../branches/domain/branch_option.dart';
import '../../../children/domain/child.dart';
import '../../domain/birthday_availability.dart';
import '../controllers/birthday_request_form_controller.dart';
import '../controllers/contact_request_form_controller.dart';
import '../formatters/kz_phone_input_formatter.dart';

class FigmaBirthdayRequestForm extends StatelessWidget {
  const FigmaBirthdayRequestForm({
    super.key,
    required this.formKey,
    required this.controller,
    required this.branch,
    required this.selectedPackage,
    required this.selectedChild,
    required this.onPickBranch,
    required this.onPickPackage,
    required this.onPickChild,
    required this.calendarPackages,
    this.calendarPrice,
    this.availability,
  });

  final GlobalKey<FormState> formKey;
  final BirthdayRequestFormController controller;
  final BranchOption branch;
  final BirthdayPackage? selectedPackage;
  final Child? selectedChild;
  final VoidCallback onPickBranch;
  final VoidCallback onPickPackage;
  final VoidCallback onPickChild;
  final Future<List<BirthdayPackage>> calendarPackages;
  final ({String label, bool weekend})? Function(DateTime, BirthdayPackage?)?
      calendarPrice;
  final BirthdayAvailabilityRepository? availability;

  @override
  Widget build(BuildContext context) => Form(
        key: formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 9, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DateGuests(
                controller: controller,
                package: selectedPackage,
                priceForDate: calendarPrice,
                branchId: branch.id,
                availability: availability,
              ),
              _PackageFit(
                packages: calendarPackages,
                guests:
                    int.tryParse(controller.guestCountController.text) ?? 10,
                onSelect: (package) => controller.updateSelectedPackage(
                  package.id,
                  selectedPackage: package,
                ),
              ),
              const SizedBox(height: 24),
              FigmaRow(
                  title: AppL10n.of(context).t('Ребёнок', 'Бала'),
                  subtitle: selectedChild?.name ??
                      AppL10n.of(context).t('Необязательно', 'Міндетті емес'),
                  onTap: onPickChild),
              FigmaRow(
                  title: AppL10n.of(context).t('Филиал', 'Бөлімше'),
                  subtitle: branch.name,
                  onTap: onPickBranch),
              FigmaRow(
                  title:
                      AppL10n.of(context).t('Пакет праздника', 'Мереке пакеті'),
                  subtitle: selectedPackage?.name ??
                      AppL10n.of(context)
                          .t('Можно выбрать позже', 'Кейін таңдауға болады'),
                  onTap: onPickPackage),
              const SizedBox(height: 12),
              if (controller.submissionErrorText != null)
                _ErrorText(controller.submissionErrorText!),
              _RequestField(
                label: AppL10n.of(context).t('Имя родителя', 'Ата-ананың аты'),
                controller: controller.nameController,
                validator: controller.validateName,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: AppL10n.of(context).t('Телефон', 'Телефон'),
                controller: controller.phoneController,
                keyboardType: TextInputType.phone,
                validator: controller.validatePhone,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: AppL10n.of(context).t('Комментарий', 'Түсініктеме'),
                controller: controller.commentController,
                lines: 4,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              Text(
                  AppL10n.of(context).t(
                      'Запрос уйдёт менеджеру филиала ${branch.name}.',
                      'Өтінім ${branch.name} бөлімшесінің менеджеріне жіберіледі.'),
                  style: figmaText(15, 21, figmaColor(context, figmaMuted),
                      nunito: true)),
            ],
          ),
        ),
      );
}

class _DateGuests extends StatefulWidget {
  const _DateGuests(
      {required this.controller,
      required this.branchId,
      this.package,
      this.priceForDate,
      this.availability});
  final BirthdayRequestFormController controller;
  final String branchId;
  final BirthdayPackage? package;
  final ({String label, bool weekend})? Function(DateTime, BirthdayPackage?)?
      priceForDate;
  final BirthdayAvailabilityRepository? availability;

  @override
  State<_DateGuests> createState() => _DateGuestsState();
}

class _DateGuestsState extends State<_DateGuests> {
  late DateTime month = widget.controller.desiredDate ?? DateTime.now();
  late Future<Map<DateTime, int>>? slots =
      widget.availability?.freeSlotsByDay(widget.branchId, month);

  @override
  void didUpdateWidget(covariant _DateGuests oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId ||
        oldWidget.availability != widget.availability) {
      slots = widget.availability?.freeSlotsByDay(widget.branchId, month);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<DateTime, int>>(
        future: slots,
        builder: (context, snapshot) => _build(context, snapshot),
      );

  Widget _build(
      BuildContext context, AsyncSnapshot<Map<DateTime, int>> snapshot) {
    final controller = widget.controller;
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final last = today.add(const Duration(days: 365));
    final first = DateTime(month.year, month.month);
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final offset = first.weekday - 1;
    final locale = Localizations.localeOf(context).languageCode;
    final monthName = DateFormat('LLLL y', locale).format(first);
    final monthTitle = monthName[0].toUpperCase() + monthName.substring(1);
    final weekdays = Localizations.localeOf(context).languageCode == 'kk'
        ? const ['Дс', 'Сс', 'Ср', 'Бс', 'Жм', 'Сб', 'Жс']
        : const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    final guests = int.tryParse(controller.guestCountController.text) ?? 10;
    final monthButtonColor =
        figmaIsDark(context) ? figmaDarkSurface : const Color(0xfffafafa);
    void move(int delta) => setState(() {
          month = DateTime(month.year, month.month + delta);
          slots = widget.availability?.freeSlotsByDay(widget.branchId, month);
        });
    void changeGuests(int delta) {
      controller.updateGuestCount((guests + delta).clamp(1, 30));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(monthTitle,
                    style: figmaText(20, 24, figmaColor(context, figmaInk))),
              ),
            ),
            _DateControl(
              label: AppL10n.of(context).t('Предыдущий месяц', 'Алдыңғы ай'),
              color: monthButtonColor,
              icon: '‹',
              diameter: 34,
              shadow: true,
              onTap: first.isAfter(DateTime(today.year, today.month))
                  ? () => move(-1)
                  : null,
            ),
            _DateControl(
              label: AppL10n.of(context).t('Следующий месяц', 'Келесі ай'),
              color: monthButtonColor,
              icon: '›',
              diameter: 34,
              shadow: true,
              onTap: DateTime(month.year, month.month + 1).isBefore(last)
                  ? () => move(1)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            for (final day in weekdays)
              Expanded(
                child: Center(
                  child: Text(day,
                      style: figmaText(12, 16, figmaColor(context, figmaMuted),
                          weight: 700, nunito: true)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            mainAxisExtent: 48,
          ),
          itemCount: offset + days,
          itemBuilder: (context, index) {
            if (index < offset) return const SizedBox.shrink();
            final date = DateTime(month.year, month.month, index - offset + 1);
            final available = !date.isBefore(today) && !date.isAfter(last);
            final selected = DateUtils.isSameDay(date, controller.desiredDate);
            final price = available
                ? widget.priceForDate?.call(date, widget.package)
                : null;
            final freeSlots =
                snapshot.connectionState == ConnectionState.done &&
                        snapshot.hasData
                    ? snapshot.data![date]
                    : null;
            final selectDate =
                available ? () => controller.updateDesiredDate(date) : null;
            return Semantics(
              button: true,
              onTap: selectDate,
              selected: selected,
              hint: freeSlots == null
                  ? null
                  : AppL10n.of(context).t('Свободных слотов: $freeSlots',
                      'Бос аралықтар: $freeSlots'),
              child: GestureDetector(
                onTap: selectDate,
                child: Container(
                  alignment: Alignment.topCenter,
                  padding: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: selected
                        ? null
                        : available
                            ? figmaSurface(context)
                            : Colors.transparent,
                    gradient: selected
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(14),
                    border: !selected && DateUtils.isSameDay(date, today)
                        ? Border.all(color: const Color(0xff8a3cff), width: 1.5)
                        : null,
                    boxShadow: selected
                        ? const [
                            BoxShadow(
                              color: Color(0x59481b94),
                              offset: Offset(0, 6),
                              blurRadius: 12,
                              spreadRadius: -2,
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${date.day}',
                          style: figmaText(
                              16,
                              22,
                              selected
                                  ? Colors.white
                                  : available
                                      ? figmaColor(context, figmaInk)
                                      : figmaIsDark(context)
                                          ? const Color(0xff625a7c)
                                          : const Color(0xffb5adc7))),
                      if (price != null)
                        Text(price.label,
                            style: figmaText(
                              10,
                              12,
                              selected
                                  ? Colors.white
                                  : price.weekend
                                      ? const Color(0xff2f6feb)
                                      : const Color(0xff1f9d55),
                              weight: 700,
                              nunito: true,
                            )),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        if (widget.priceForDate != null) ...[
          const SizedBox(height: 20),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _PriceLegend(
                color: const Color(0xff1f9d55),
                label: AppL10n.of(context).t('Будни −30%', 'Жұмыс күні −30%'),
              ),
              _PriceLegend(
                color: const Color(0xff2f6feb),
                label: AppL10n.of(context)
                    .t('Выходные и праздники', 'Демалыс, мереке күндері'),
              ),
            ],
          ),
        ],
        if (widget.availability != null &&
            DateUtils.isSameMonth(controller.desiredDate, month)) ...[
          const SizedBox(height: 8),
          Text(
            snapshot.connectionState == ConnectionState.waiting
                ? AppL10n.of(context)
                    .t('Проверяем свободное время…', 'Бос уақыт тексерілуде…')
                : snapshot.hasError ||
                        snapshot.data?[
                                DateUtils.dateOnly(controller.desiredDate!)] ==
                            null
                    ? AppL10n.of(context).t('Доступность времени неизвестна',
                        'Уақыттың қолжетімділігі белгісіз')
                    : AppL10n.of(context).t(
                        'Свободных временных слотов: ${snapshot.data![DateUtils.dateOnly(controller.desiredDate!)]}',
                        'Бос уақыт аралықтары: ${snapshot.data![DateUtils.dateOnly(controller.desiredDate!)]}',
                      ),
            style: figmaText(12, 16, figmaColor(context, figmaMuted),
                nunito: true),
          ),
        ],
        SizedBox(height: widget.priceForDate != null ? 14 : 50),
        Container(
          constraints: const BoxConstraints(minHeight: 80),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: figmaSurface(context),
            borderRadius: BorderRadius.circular(24),
            boxShadow: const [
              BoxShadow(
                color: Color(0x17481b94),
                offset: Offset(0, 6),
                blurRadius: 16,
                spreadRadius: -2,
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppL10n.of(context).t('Сколько детей?', 'Қанша бала?'),
                      style: figmaText(18, 24, figmaColor(context, figmaInk)),
                    ),
                    Text(
                        AppL10n.of(context)
                            .t('включая именинника', 'Туған күн иесін қоса'),
                        style: figmaText(
                            12, 16, figmaColor(context, figmaMuted),
                            weight: 500, nunito: true)),
                  ],
                ),
              ),
              _DateControl(
                label: AppL10n.of(context).t('Уменьшить', 'Азайту'),
                color: figmaIsDark(context)
                    ? figmaDarkBackground
                    : const Color(0xfff1eaff),
                icon: '−',
                diameter: 40,
                onTap: guests > 1 ? () => changeGuests(-1) : null,
              ),
              Container(
                width: 60,
                padding: const EdgeInsets.only(left: 8),
                child: Text('$guests',
                    textAlign: TextAlign.center,
                    style: figmaText(
                        28,
                        34,
                        figmaIsDark(context)
                            ? figmaDarkHeading
                            : const Color(0xff481b94))),
              ),
              _DateControl(
                label: AppL10n.of(context).t('Увеличить', 'Көбейту'),
                color: figmaPurple,
                icon: '+',
                foreground: Colors.white,
                diameter: 40,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                ),
                onTap: guests < 30 ? () => changeGuests(1) : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PriceLegend extends StatelessWidget {
  const _PriceLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label,
              style: figmaText(12, 16, figmaColor(context, figmaMuted),
                  nunito: true)),
        ],
      );
}

class _PackageFit extends StatelessWidget {
  const _PackageFit(
      {required this.packages, required this.guests, required this.onSelect});

  final Future<List<BirthdayPackage>> packages;
  final int guests;
  final ValueChanged<BirthdayPackage> onSelect;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<BirthdayPackage>>(
        future: packages,
        builder: (context, snapshot) {
          final items = <({BirthdayPackage package, int capacity})>[];
          for (final package in snapshot.data ?? const <BirthdayPackage>[]) {
            final capacity = RegExp(
                    r'^\s*(?:до\s+)?(\d+)\s+(?:дет|реб|гост|бала|қонақ)',
                    caseSensitive: false)
                .firstMatch(package.guestLabel);
            final count =
                capacity == null ? null : int.tryParse(capacity.group(1)!);
            if (count != null && birthdayArtwork(package.name) != null) {
              items.add((package: package, capacity: count));
            }
          }
          if (items.isEmpty) return const SizedBox.shrink();
          final l = AppL10n.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 16),
              Text(
                  l.t('Подходит для $guests детей',
                      '$guests балаға сай келеді'),
                  style: figmaText(16, 22, figmaColor(context, figmaInk))),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final item in items)
                    Semantics(
                      button: item.capacity >= guests,
                      child: GestureDetector(
                        onTap: item.capacity >= guests
                            ? () => onSelect(item.package)
                            : null,
                        child: Opacity(
                          opacity: item.capacity >= guests ? 1 : 0.55,
                          child: Container(
                            width: 106,
                            height: 72,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: figmaSurface(context),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: const [
                                BoxShadow(
                                    color: Color(0x17481b94),
                                    offset: Offset(0, 6),
                                    blurRadius: 16,
                                    spreadRadius: -2)
                              ],
                            ),
                            child: Row(
                              children: [
                                Image.asset(birthdayArtwork(item.package.name)!,
                                    width: 40,
                                    height: 40,
                                    fit: BoxFit.contain,
                                    excludeFromSemantics: true),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                          item.package.name
                                                  .toUpperCase()
                                                  .startsWith('BOOM')
                                              ? 'BOOM'
                                              : item.package.name
                                                  .replaceAll(' PARTY', ''),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: figmaText(12, 16,
                                              figmaColor(context, figmaInk),
                                              weight: 700, nunito: true)),
                                      Text(
                                          l.t('до ${item.capacity}',
                                              '${item.capacity} дейін'),
                                          style: figmaText(11, 14,
                                              figmaColor(context, figmaMuted),
                                              weight: 500, nunito: true)),
                                      Icon(
                                        item.capacity >= guests
                                            ? Icons.check
                                            : Icons.close,
                                        size: 16,
                                        color: item.capacity >= guests
                                            ? const Color(0xff1f9d55)
                                            : const Color(0xffc0392b),
                                      ),
                                    ],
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
            ],
          );
        },
      );
}

class _DateControl extends StatelessWidget {
  const _DateControl({
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
    this.foreground,
    this.diameter = 34,
    this.gradient,
    this.shadow = false,
  });

  final String label;
  final Color color;
  final String icon;
  final VoidCallback? onTap;
  final Color? foreground;
  final double diameter;
  final Gradient? gradient;
  final bool shadow;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 44,
            child: Center(
              child: Container(
                width: diameter,
                height: diameter,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: gradient == null ? color : null,
                  gradient: gradient,
                  shape: BoxShape.circle,
                  boxShadow: shadow
                      ? const [
                          BoxShadow(
                            color: Color(0x1a481b94),
                            offset: Offset(0, 3),
                            blurRadius: 8,
                          ),
                        ]
                      : null,
                ),
                child: Text(icon,
                    style: figmaText(
                        diameter == 40 ? 24 : 20,
                        diameter == 40 ? 30 : 26,
                        foreground ??
                            (figmaIsDark(context)
                                ? figmaDarkHeading
                                : const Color(0xff481b94)))),
              ),
            ),
          ),
        ),
      );
}

class FigmaContactRequestForm extends StatelessWidget {
  const FigmaContactRequestForm({
    super.key,
    required this.formKey,
    required this.controller,
    this.contextLabel,
  });

  final GlobalKey<FormState> formKey;
  final ContactRequestFormController controller;
  final String? contextLabel;

  @override
  Widget build(BuildContext context) => Form(
        key: formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (contextLabel != null)
                Text(contextLabel!,
                    style: figmaText(18, 24, figmaColor(context, figmaInk))),
              if (contextLabel != null) ...[
                const SizedBox(height: 8),
                Text(
                    AppL10n.of(context).t(
                        'Запрос уйдёт менеджеру по выбранному филиалу.',
                        'Өтінім таңдалған бөлімшенің менеджеріне жіберіледі.'),
                    style: figmaText(15, 21, figmaColor(context, figmaMuted),
                        nunito: true)),
                const SizedBox(height: 16),
              ],
              if (controller.submissionErrorText != null)
                _ErrorText(controller.submissionErrorText!),
              _RequestField(
                label: AppL10n.of(context).t('Имя родителя', 'Ата-ананың аты'),
                controller: controller.nameController,
                validator: controller.validateName,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: AppL10n.of(context).t('Телефон', 'Телефон'),
                controller: controller.phoneController,
                keyboardType: TextInputType.phone,
                validator: controller.validatePhone,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: 'Email',
                controller: controller.emailController,
                keyboardType: TextInputType.emailAddress,
                validator: controller.validateEmail,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: AppL10n.of(context)
                    .t('Что нужно уточнить', 'Нені нақтылау керек'),
                controller: controller.messageController,
                lines: 4,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
            ],
          ),
        ),
      );
}

class _RequestField extends StatelessWidget {
  const _RequestField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.validator,
    this.keyboardType,
    this.lines = 1,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final int lines;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: keyboardType == TextInputType.phone
              ? [KzPhoneInputFormatter()]
              : null,
          maxLines: lines,
          validator: validator,
          onChanged: onChanged,
          style: figmaText(16, 22, figmaColor(context, figmaInk), nunito: true),
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: figmaSurface(context),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Color(0xffd9ccf5)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(18),
              borderSide: const BorderSide(color: Color(0xffd9ccf5)),
            ),
          ),
        ),
      );
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(message, style: figmaText(15, 21, const Color(0xffb3261e))),
      );
}
