import 'package:flutter/material.dart';

import '../../../availability/data/api_availability_repository.dart';
import '../../../availability/domain/availability.dart';
import '../../../availability/domain/availability_views.dart';
import '../../../../core/utils/result.dart';
import 'v1_state_view.dart';

/// Month calendar over the frozen availability contract. A day is selectable only when the server marks it as having a
/// free room. A failed call shows an error with a retry; it never shows the days as free.
class V1AvailabilityCalendar extends StatefulWidget {
  const V1AvailabilityCalendar({
    super.key,
    required this.repository,
    required this.branchId,
    required this.month,
    required this.selectedDate,
    required this.onSelectDate,
    required this.minDate,
  });

  final ApiAvailabilityRepository repository;
  final String branchId;

  /// "YYYY-MM".
  final String month;
  final String? selectedDate;
  final ValueChanged<String> onSelectDate;

  /// Dates before this one are not offered ("YYYY-MM-DD").
  final String minDate;

  @override
  State<V1AvailabilityCalendar> createState() => _V1AvailabilityCalendarState();
}

class _V1AvailabilityCalendarState extends State<V1AvailabilityCalendar> {
  late Future<AvailabilityMonthView> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant V1AvailabilityCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month || oldWidget.branchId != widget.branchId) {
      _load();
    }
  }

  void _load() {
    _future = _fetch();
  }

  Future<AvailabilityMonthView> _fetch() async {
    final result = await widget.repository.month(
      branchId: widget.branchId,
      month: widget.month,
    );
    if (result is Failure<AvailabilityResponse>) throw _CalendarError(result.message);
    final data = (result as Success<AvailabilityResponse>).data;
    return buildMonthView(
      response: data,
      branchId: widget.branchId,
      month: widget.month,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AvailabilityMonthView>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const V1StateView.loading(message: 'Загружаем свободные даты…');
        }
        if (snapshot.hasError) {
          final message = snapshot.error is _CalendarError
              ? (snapshot.error as _CalendarError).message
              : 'Календарь временно недоступен';
          return V1StateView.error(
            error: message,
            onRetry: () => setState(_load),
          );
        }
        return _Grid(
          view: snapshot.data!,
          selectedDate: widget.selectedDate,
          minDate: widget.minDate,
          onSelectDate: widget.onSelectDate,
        );
      },
    );
  }
}

class _CalendarError implements Exception {
  const _CalendarError(this.message);

  final String message;
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.view,
    required this.selectedDate,
    required this.minDate,
    required this.onSelectDate,
  });

  final AvailabilityMonthView view;
  final String? selectedDate;
  final String minDate;
  final ValueChanged<String> onSelectDate;

  @override
  Widget build(BuildContext context) {
    final dates = view.days.keys.toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final date in dates)
              _DayChip(
                date: date,
                state: view.days[date]!,
                selected: date == selectedDate,
                enabled: date.compareTo(minDate) >= 0 &&
                    view.days[date] != DayState.full,
                onTap: () => onSelectDate(date),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Выберите день. Серые даты заняты, на остальные можно отправить заявку.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.date,
    required this.state,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String date;
  final DayState state;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final day = date.substring(8, 10);
    final scheme = Theme.of(context).colorScheme;
    final color = !enabled
        ? scheme.surfaceContainerHighest
        : selected
            ? scheme.primary
            : state == DayState.partial
                ? scheme.tertiaryContainer
                : scheme.surface;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: '$day: ${switch (state) {
        DayState.free => 'свободно',
        DayState.partial => 'есть свободные места',
        DayState.full => 'занято',
      }}',
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Text(
            day,
            style: TextStyle(
              color: enabled ? null : scheme.onSurfaceVariant,
              decoration: enabled ? null : TextDecoration.lineThrough,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}
