import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../core/design_system/widgets/sk_card.dart';
import '../../../../core/utils/result.dart';
import '../../../availability/data/api_availability_repository.dart';
import '../../../birthdays/domain/birthday_package.dart';
import '../../../birthdays/domain/birthday_package_repository.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../branches/domain/branch_repository.dart';
import '../../../children/domain/child.dart';
import '../../../children/domain/children_repository.dart';
import '../../../profile/domain/profile_repository.dart';
import '../../../profile/domain/user_profile.dart';
import '../../../requests/domain/birthday_request_payload.dart';
import '../../../requests/domain/birthday_request_repository.dart';
import '../../../requests/domain/birthday_request_submission.dart';
import '../widgets/v1_availability_calendar.dart';
import '../widgets/v1_state_view.dart';
import 'v1_page_scaffold.dart';

/// Everything the request needs from the server. Built once by the router from the service registry.
class V1RequestDeps {
  const V1RequestDeps({
    required this.branches,
    required this.packages,
    required this.children,
    required this.requests,
    required this.profile,
    required this.availability,
    required this.selectedBranchId,
  });

  final BranchRepository branches;
  final BirthdayPackageRepository packages;
  final ChildrenRepository children;
  final BirthdayRequestRepository requests;
  final ProfileRepository profile;
  final ApiAvailabilityRepository availability;

  /// The branch the parent chose. The request is sent to that branch and no other.
  final String Function() selectedBranchId;
}

/// A birthday request as a parent sends it. What the server does not accept is not on this screen: no room, no slot
/// (the lead contract has no such fields yet), no payment.
class V1BirthdayRequestPage extends StatefulWidget {
  const V1BirthdayRequestPage({
    super.key,
    required this.deps,
    this.initialPackage,
    this.today,
  });

  final V1RequestDeps deps;
  final BirthdayPackage? initialPackage;

  /// Overridable for tests (the local calendar day in Asia/Almaty).
  final DateTime? today;

  @override
  State<V1BirthdayRequestPage> createState() => _V1BirthdayRequestPageState();
}

class _Loaded {
  const _Loaded({
    required this.branch,
    required this.packages,
    required this.children,
    required this.profile,
  });

  final BranchOption branch;
  final List<BirthdayPackage> packages;
  final List<Child> children;
  final UserProfile profile;
}

class _V1BirthdayRequestPageState extends State<V1BirthdayRequestPage> {
  late Future<_Loaded> _future;

  // The idempotency key is created once per form: a retry after a timeout sends the SAME key, so the server cannot
  // create a second request for one tap.
  final String _idempotencyKey = const Uuid().v4();

  String? _childId;
  String? _packageId;
  String? _date;
  int? _guests;
  final _comment = TextEditingController();
  bool _submitting = false;
  String? _error;
  BirthdayRequestSubmission? _done;
  final _guestsController = TextEditingController();

  DateTime get _today {
    final now = widget.today ?? DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  String get _minDate => _iso(_today);

  @override
  void initState() {
    super.initState();
    _packageId = widget.initialPackage?.id;
    _future = _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    _guestsController.dispose();
    super.dispose();
  }

  Future<_Loaded> _load() async {
    final branchId = widget.deps.selectedBranchId();
    if (branchId.isEmpty) {
      throw StateError('Филиал не выбран');
    }
    final branch = await widget.deps.branches.getBranch(branchId);
    final packages = await widget.deps.packages.listPackages(branchId: branch.id);
    final children = _unwrap(await widget.deps.children.fetchChildren(), 'Дети временно недоступны');
    final profile = _unwrap(await widget.deps.profile.fetchProfile(), 'Профиль временно недоступен');
    if (_childId == null && children.isNotEmpty) _childId = children.first.id;
    return _Loaded(
      branch: branch,
      packages: packages,
      children: children,
      profile: profile,
    );
  }

  static T _unwrap<T>(Result<T> result, String message) {
    if (result is Success<T>) return result.data;
    throw StateError(message);
  }

  Widget _buildForm(_Loaded data) {
    final selectedPackage = data.packages.where((p) => p.id == _packageId).firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Филиал: ${data.branch.name}'),
        const SizedBox(height: 16),
        if (data.children.isEmpty)
          _AddChildCard(
            repository: widget.deps.children,
            onAdded: _reload,
          )
        else
          DropdownButtonFormField<String>(
            key: ValueKey<String?>('child-$_childId'),
            initialValue: _childId,
            decoration: const InputDecoration(labelText: 'Именинник'),
            items: [
              for (final c in data.children)
                DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => setState(() => _childId = v),
          ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String?>(
          key: ValueKey<String?>('package-$_packageId'),
          initialValue: _packageId,
          decoration: const InputDecoration(labelText: 'Пакет'),
          items: [
            for (final p in data.packages)
              DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
            const DropdownMenuItem<String?>(value: null, child: Text('Ещё не определились')),
          ],
          onChanged: (v) => setState(() => _packageId = v),
        ),
        if (selectedPackage != null) ...[
          const SizedBox(height: 8),
          Text(selectedPackage.priceLabel),
        ],
        const SizedBox(height: 20),
        Text('Дата праздника', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        if (AppEnvironment.calendarEnabled)
          V1AvailabilityCalendar(
            repository: widget.deps.availability,
            branchId: data.branch.id,
            month: (_date ?? _minDate).substring(0, 7),
            selectedDate: _date,
            minDate: _minDate,
            onSelectDate: (d) => setState(() => _date = d),
          )
        else
          SkCard(
            child: Text(
              _date == null
                  ? 'Свободные даты появятся здесь, когда календарь включат. Пока выберите желаемую дату — менеджер подтвердит её.'
                  : 'Выбрано: $_date. Менеджер подтвердит дату.',
            ),
          ),
        // With the calendar on, the calendar is the only date input: a free picker would let a busy day through.
        if (!AppEnvironment.calendarEnabled) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                firstDate: _today,
                lastDate: _today.add(const Duration(days: 365)),
                initialDate: _today,
              );
              if (picked != null) setState(() => _date = _iso(picked));
            },
            child: const Text('Выбрать дату'),
          ),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _guestsController,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Сколько гостей (необязательно)'),
          onChanged: (v) => _guests = int.tryParse(v.trim()),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _comment,
          maxLength: 1000,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Пожелания (необязательно)'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _submitting ? null : () => _submit(data),
          child: Text(_submitting ? 'Отправляем…' : 'Отправить заявку'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Заявка не бронирует время. Менеджер свяжется с вами и подтвердит дату. Оплаты в приложении нет.',
        ),
      ],
    );
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _submit(_Loaded data) async {
    final problem = _validate(data);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final payload = BirthdayRequestPayload(
      branchId: data.branch.id,
      name: data.profile.fullName,
      phone: data.profile.phone ?? '',
      preferredDate: DateTime.parse(_date!),
      guestCount: _guests ?? 1,
      childId: _childId,
      packageId: _packageId,
      comment: _comment.text.trim().isEmpty ? null : _comment.text.trim(),
      idempotencyKey: _idempotencyKey,
    );
    final result = await widget.deps.requests.submitBirthdayRequest(payload);
    if (!mounted) return;
    switch (result) {
      case Success<BirthdayRequestSubmission>(:final data):
        setState(() {
          _submitting = false;
          _done = data;
        });
      case Failure<BirthdayRequestSubmission>(:final message):
        setState(() {
          _submitting = false;
          _error = message;
        });
    }
  }

  String? _validate(_Loaded data) {
    if (data.children.isNotEmpty && _childId == null) return 'Выберите ребёнка';
    if (_date == null) return 'Выберите дату праздника';
    if (_guests == null && _guestsController.text.trim().isNotEmpty) {
      return 'Укажите число гостей цифрами';
    }
    if (data.profile.phone == null || data.profile.phone!.isEmpty) {
      return 'В профиле не указан телефон';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return V1PageScaffold(
      title: 'Заявка на праздник',
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const V1StateView.loading();
          }
          if (snapshot.hasError) {
            return V1StateView.error(
              error: 'Не удалось открыть заявку. Проверьте связь и попробуйте снова.',
              onRetry: _reload,
            );
          }
          final data = snapshot.data!;
          if (_done != null) return _Done(submission: _done!);
          return _buildForm(data);
        },
      ),
    );
  }
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _Done extends StatelessWidget {
  const _Done({required this.submission});

  final BirthdayRequestSubmission submission;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text('Заявка принята', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          const Text('Менеджер свяжется с вами. Статус заявки появится на главной.'),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Готово'),
          ),
        ],
      ),
    );
  }
}

class _AddChildCard extends StatefulWidget {
  const _AddChildCard({required this.repository, required this.onAdded});

  final ChildrenRepository repository;
  final VoidCallback onAdded;

  @override
  State<_AddChildCard> createState() => _AddChildCardState();
}

class _AddChildCardState extends State<_AddChildCard> {
  final _name = TextEditingController();
  DateTime? _birthDate;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2 || _birthDate == null) {
      setState(() => _error = 'Укажите имя и дату рождения');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.repository.createChild(
      name: name,
      birthDate: _birthDate!,
      gender: ChildGender.unspecified,
    );
    if (!mounted) return;
    if (result is Success<Child>) {
      widget.onAdded();
    } else {
      setState(() {
        _busy = false;
        _error = 'Не удалось сохранить. Попробуйте ещё раз.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Добавьте ребёнка, чтобы отправить заявку'),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Имя ребёнка'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                firstDate: DateTime(now.year - 18),
                lastDate: now,
                initialDate: DateTime(now.year - 5),
              );
              if (picked != null) setState(() => _birthDate = picked);
            },
            child: Text(_birthDate == null ? 'Дата рождения' : _iso(_birthDate!)),
          ),
          if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: const Text('Сохранить ребёнка'),
          ),
        ],
      ),
    );
  }
}
