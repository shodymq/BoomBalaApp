import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../birthdays/domain/birthday_package.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../children/domain/child.dart';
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
  });

  final GlobalKey<FormState> formKey;
  final BirthdayRequestFormController controller;
  final BranchOption branch;
  final BirthdayPackage? selectedPackage;
  final Child? selectedChild;
  final VoidCallback onPickBranch;
  final VoidCallback onPickPackage;
  final VoidCallback onPickChild;

  @override
  Widget build(BuildContext context) => Form(
        key: formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _DateGuests(controller: controller),
              const SizedBox(height: 24),
              FigmaRow(
                  title: 'Ребёнок',
                  subtitle: selectedChild?.name ?? 'Необязательно',
                  onTap: onPickChild),
              FigmaRow(
                  title: 'Филиал', subtitle: branch.name, onTap: onPickBranch),
              FigmaRow(
                  title: 'Пакет праздника',
                  subtitle: selectedPackage?.name ?? 'Можно выбрать позже',
                  onTap: onPickPackage),
              const SizedBox(height: 12),
              if (controller.submissionErrorText != null)
                _ErrorText(controller.submissionErrorText!),
              _RequestField(
                label: 'Имя родителя',
                controller: controller.nameController,
                validator: controller.validateName,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: 'Телефон',
                controller: controller.phoneController,
                keyboardType: TextInputType.phone,
                validator: controller.validatePhone,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: 'Комментарий',
                controller: controller.commentController,
                lines: 4,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              Text('Запрос уйдёт менеджеру филиала ${branch.name}.',
                  style: figmaText(15, 21, figmaMuted, nunito: true)),
            ],
          ),
        ),
      );
}

class _DateGuests extends StatefulWidget {
  const _DateGuests({required this.controller});
  final BirthdayRequestFormController controller;

  @override
  State<_DateGuests> createState() => _DateGuestsState();
}

class _DateGuestsState extends State<_DateGuests> {
  late DateTime month = widget.controller.desiredDate ?? DateTime.now();

  @override
  Widget build(BuildContext context) {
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
    void move(int delta) => setState(() {
          month = DateTime(month.year, month.month + delta);
        });
    void changeGuests(int delta) {
      controller.guestCountController.text =
          (guests + delta).clamp(1, 30).toString();
      controller.clearTransientFeedback();
      setState(() {});
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(monthTitle, style: figmaText(20, 26, figmaInk)),
            ),
            IconButton.filled(
              style: IconButton.styleFrom(
                  backgroundColor: const Color(0xfffafafa),
                  disabledBackgroundColor: const Color(0xfffafafa)),
              tooltip: 'Предыдущий месяц',
              onPressed: first.isAfter(DateTime(today.year, today.month))
                  ? () => move(-1)
                  : null,
              icon: const Icon(Icons.chevron_left, color: figmaPurple),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(
                  backgroundColor: const Color(0xfffafafa),
                  disabledBackgroundColor: const Color(0xfffafafa)),
              tooltip: 'Следующий месяц',
              onPressed: DateTime(month.year, month.month + 1).isBefore(last)
                  ? () => move(1)
                  : null,
              icon: const Icon(Icons.chevron_right, color: figmaPurple),
            ),
          ],
        ),
        Row(
          children: [
            for (final day in weekdays)
              Expanded(
                child: Center(
                  child: Text(day,
                      style: figmaText(12, 16, figmaMuted, nunito: true)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
          ),
          itemCount: offset + days,
          itemBuilder: (context, index) {
            if (index < offset) return const SizedBox.shrink();
            final date = DateTime(month.year, month.month, index - offset + 1);
            final available = !date.isBefore(today) && !date.isAfter(last);
            final selected = DateUtils.isSameDay(date, controller.desiredDate);
            return Semantics(
              button: true,
              selected: selected,
              child: InkWell(
                onTap:
                    available ? () => controller.updateDesiredDate(date) : null,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? figmaPurple
                        : available
                            ? const Color(0xfffafafa)
                            : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text('${date.day}',
                      style: figmaText(
                          16,
                          22,
                          selected
                              ? Colors.white
                              : available
                                  ? figmaInk
                                  : const Color(0xffb5adc7))),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xfffafafa),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              Expanded(
                  child: Text('Сколько гостей?',
                      style: figmaText(18, 24, figmaInk))),
              IconButton(
                tooltip: 'Уменьшить',
                onPressed: guests > 1 ? () => changeGuests(-1) : null,
                icon: const Icon(Icons.remove, color: figmaPurple),
              ),
              Text('$guests', style: figmaText(24, 30, figmaPurple)),
              IconButton(
                tooltip: 'Увеличить',
                onPressed: guests < 30 ? () => changeGuests(1) : null,
                icon: const Icon(Icons.add, color: figmaPurple),
              ),
            ],
          ),
        ),
      ],
    );
  }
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
                Text(contextLabel!, style: figmaText(18, 24, figmaInk)),
              if (contextLabel != null) ...[
                const SizedBox(height: 8),
                Text('Запрос уйдёт менеджеру по выбранному филиалу.',
                    style: figmaText(15, 21, figmaMuted, nunito: true)),
                const SizedBox(height: 16),
              ],
              if (controller.submissionErrorText != null)
                _ErrorText(controller.submissionErrorText!),
              _RequestField(
                label: 'Имя родителя',
                controller: controller.nameController,
                validator: controller.validateName,
                onChanged: (_) => controller.clearTransientFeedback(),
              ),
              _RequestField(
                label: 'Телефон',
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
                label: 'Что нужно уточнить',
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
          style: figmaText(16, 22, figmaInk, nunito: true),
          decoration: InputDecoration(
            labelText: label,
            filled: true,
            fillColor: const Color(0xfffafafa),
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
