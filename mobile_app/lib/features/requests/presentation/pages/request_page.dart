import 'package:flutter/material.dart';
import '../../../../core/design_system/motion/bb_motion.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/router/nested_navigation.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../birthdays/domain/birthday_package.dart';
import '../../../birthdays/domain/birthday_package_repository.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../branches/domain/branch_repository.dart';
import '../../../branches/presentation/controllers/selected_branch_controller.dart';
import '../../../children/domain/child.dart';
import '../../../children/presentation/controllers/children_controller.dart';
import '../../../profile/domain/user_profile.dart';
import '../../domain/birthday_request_repository.dart';
import '../../domain/birthday_availability.dart';
import '../../data/api_birthday_availability_repository.dart';
import '../../domain/contact_request_repository.dart';
import '../../domain/birthday_request_submission.dart';
import '../../domain/contact_request_submission.dart';
import '../../domain/request_type.dart';
import '../controllers/birthday_request_form_controller.dart';
import '../controllers/contact_request_form_controller.dart';
import '../models/request_page_args.dart';
import 'figma_request_form.dart';

class RequestPageData {
  const RequestPageData({
    required this.branches,
    required this.selectedBranch,
    required this.children,
    required this.packages,
    required this.birthdays,
    required this.contacts,
    this.profile,
    this.submissionDescription,
    this.calendarPrice,
    this.availability,
  });

  final BranchRepository branches;
  final SelectedBranchController selectedBranch;
  final ChildrenController children;
  final BirthdayPackageRepository packages;
  final BirthdayRequestRepository birthdays;
  final ContactRequestRepository contacts;
  final UserProfile? profile;
  final String? submissionDescription;
  final ({String label, bool weekend})? Function(DateTime, BirthdayPackage?)?
      calendarPrice;
  final BirthdayAvailabilityRepository? availability;
}

class RequestPage extends StatefulWidget {
  const RequestPage({super.key, this.args, this.data});

  final RequestPageArgs? args;
  final RequestPageData? data;

  @override
  State<RequestPage> createState() => _RequestPageState();
}

class _RequestPageState extends State<RequestPage> {
  BranchRepository get _branches =>
      widget.data?.branches ?? ServiceRegistry.branchRepository;
  SelectedBranchController get _branch =>
      widget.data?.selectedBranch ?? ServiceRegistry.selectedBranchController;
  ChildrenController get _children =>
      widget.data?.children ?? ServiceRegistry.childrenController;
  BirthdayPackageRepository get _packages =>
      widget.data?.packages ?? ServiceRegistry.birthdayPackageRepository;
  final _birthdayFormKey = GlobalKey<FormState>();
  final _contactFormKey = GlobalKey<FormState>();
  late final BirthdayRequestFormController _birthdayController;
  late final ContactRequestFormController _contactController;
  late final RequestType _selectedType;
  late final String? _contactContextLabel;
  late final BirthdayAvailabilityRepository? _availability = widget.data == null
      ? ApiBirthdayAvailabilityRepository(ServiceRegistry.apiClient)
      : widget.data!.availability;
  String? _calendarBranchId;
  Future<List<BirthdayPackage>>? _calendarPackages;

  Future<List<BirthdayPackage>> _packagesForCalendar(String branchId) {
    if (_calendarBranchId != branchId) {
      _calendarBranchId = branchId;
      _calendarPackages = _packages.listPackages(branchId: branchId);
    }
    return _calendarPackages!;
  }

  @override
  void initState() {
    super.initState();
    _selectedType = widget.args?.initialType ?? RequestType.birthdayRequest;
    _contactContextLabel = widget.args?.initialContactContextLabel;
    _birthdayController = BirthdayRequestFormController(
      repository:
          widget.data?.birthdays ?? ServiceRegistry.birthdayRequestRepository,
      packageRepository: _packages,
      initialPackageId: widget.args?.initialPackageId,
      initialPackage: widget.args?.initialPackage,
      initialChildId: widget.args?.initialChildId,
      initialPreferredDate: widget.args?.initialPreferredDate,
      sourceCampaignId: widget.args?.sourceCampaignId,
      birthdayCycleId: widget.args?.birthdayCycleId,
    );
    _contactController = ContactRequestFormController(
      repository:
          widget.data?.contacts ?? ServiceRegistry.contactRequestRepository,
      initialMessage: widget.args?.initialContactMessage,
    );
    final profile = widget.data == null
        ? ServiceRegistry.profileController.profile
        : widget.data!.profile;
    if (profile != null) {
      _birthdayController.nameController.text = profile.firstName ?? '';
      _birthdayController.phoneController.text = profile.phone ?? '';
    }
    if ((widget.data != null ||
            ServiceRegistry.mobileAuthController.isAuthenticated) &&
        _children.status == ChildrenStatus.loading) {
      _children.load();
    }
    _children.addListener(_selectInitialChild);
    _selectInitialChild();
  }

  @override
  void dispose() {
    _birthdayController.dispose();
    _children.removeListener(_selectInitialChild);
    _contactController.dispose();
    super.dispose();
  }

  void _selectInitialChild() {
    _birthdayController.selectInitialChild(
      _children.children,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!AppEnvironment.requestFormsEnabled) {
      return const _RequestFormsUnavailable();
    }
    return AnimatedBuilder(
      animation: Listenable.merge([
        _birthdayController,
        _contactController,
        _branch,
        _children,
      ]),
      builder: (context, _) {
        final l = AppL10n.of(context);
        final branch = _branch.selectedBranch;
        final package = _birthdayController.selectedPackage;
        final birthdaySubmission = _birthdayController.submission;
        final contactSubmission = _contactController.submission;
        final isBirthdayRequest = _selectedType.isBirthdayRequest;
        final hasSubmission = isBirthdayRequest
            ? birthdaySubmission != null
            : contactSubmission != null;

        return FigmaScreen(
          boldBack: true,
          title: hasSubmission
              ? (isBirthdayRequest
                  ? l.t(_selectedType.successTitle, 'Өтінім қабылданды')
                  : l.t(_selectedType.successTitle, 'Сұрау жіберілді'))
              : isBirthdayRequest
                  ? l.t('Дата и гости', 'Күн және қонақтар')
                  : l.t(_selectedType.screenTitle, 'Менеджерге'),
          onBack: () => popNestedOrHome(context),
          footer: hasSubmission
              ? null
              : FigmaFooter(
                  label: isBirthdayRequest
                      ? l.t(_selectedType.submitButtonLabel, 'Өтінім жіберу')
                      : l.t(_selectedType.submitButtonLabel, 'Сұрау жіберу'),
                  onPressed:
                      _isSubmitting ? null : () => _submitActiveForm(branch),
                ),
          body: hasSubmission
              ? isBirthdayRequest
                  ? _RequestSuccessView(
                      key: const ValueKey('birthday-request-success'),
                      branch: branch,
                      selectedPackage: package,
                      selectedDate: _birthdayController.desiredDate,
                      type: RequestType.birthdayRequest,
                      submission: birthdaySubmission!,
                      description: widget.data?.submissionDescription,
                      onBackHome: () =>
                          Navigator.of(context).pushNamedAndRemoveUntil(
                        AppRoutes.home,
                        (route) => false,
                      ),
                      onCreateAnother: () => _birthdayController.resetForm(
                        preserveSelectedPackage: package != null,
                      ),
                    )
                  : _ContactRequestSuccessView(
                      key: const ValueKey('contact-request-success'),
                      submission: contactSubmission!,
                      description: widget.data?.submissionDescription,
                      contextLabel: _contactContextLabel,
                      onBackHome: () =>
                          Navigator.of(context).pushNamedAndRemoveUntil(
                        AppRoutes.home,
                        (route) => false,
                      ),
                      onCreateAnother: _contactController.resetForm,
                    )
              : isBirthdayRequest
                  ? FigmaBirthdayRequestForm(
                      key: const ValueKey('birthday-request-form'),
                      formKey: _birthdayFormKey,
                      controller: _birthdayController,
                      branch: branch,
                      selectedPackage: package,
                      calendarPackages: _packagesForCalendar(branch.id),
                      calendarPrice: widget.data?.calendarPrice,
                      availability: _availability,
                      selectedChild: _birthdayController.selectedChild,
                      onPickBranch: _showBranchPicker,
                      onPickPackage: _showPackagePicker,
                      onPickChild: _showChildPicker,
                    )
                  : FigmaContactRequestForm(
                      key: const ValueKey('contact-request-form'),
                      formKey: _contactFormKey,
                      controller: _contactController,
                      contextLabel: _contactContextLabel,
                    ),
        );
      },
    );
  }

  bool get _isSubmitting => _selectedType.isBirthdayRequest
      ? _birthdayController.isSubmitting
      : _contactController.isSubmitting;

  Future<void> _submitActiveForm(BranchOption branch) async {
    if (_selectedType.isBirthdayRequest) {
      await _submitBirthdayForm(branch);
      return;
    }

    await _submitContactForm();
  }

  Future<void> _submitBirthdayForm(BranchOption branch) async {
    FocusScope.of(context).unfocus();

    final formIsValid = _birthdayFormKey.currentState?.validate() ?? false;
    final selectionsAreValid = _birthdayController.validateSelections();

    if (!formIsValid || !selectionsAreValid) {
      return;
    }

    await _birthdayController.submit(branchId: branch.id);
  }

  Future<void> _submitContactForm() async {
    FocusScope.of(context).unfocus();

    final formIsValid = _contactFormKey.currentState?.validate() ?? false;
    if (!formIsValid) {
      return;
    }

    await _contactController.submit();
  }

  Future<void> _showBranchPicker() async {
    List<BranchOption> branches;
    try {
      branches = await _branches.listBranches();
    } catch (_) {
      if (mounted) {
        _showLoadError('Не удалось загрузить филиалы. Попробуйте позже.');
      }
      return;
    }

    if (branches.isEmpty) {
      _showLoadError('Список филиалов пока недоступен.');
      return;
    }

    if (!mounted) {
      return;
    }

    final selectedBranchId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: figmaBackground,
      builder: (context) => _SelectionSheet<BranchOption>(
        title: 'Выберите филиал',
        items: branches,
        currentId: _branch.selectedBranchId,
        titleBuilder: (branch) => branch.name,
        subtitleBuilder: (branch) => branch.address,
        itemIdBuilder: (branch) => branch.id,
      ),
    );

    if (selectedBranchId == null) {
      return;
    }

    await _branch.selectBranch(
      selectedBranchId,
    );
  }

  Future<void> _showPackagePicker() async {
    List<BirthdayPackage> packages;
    try {
      packages = await _packages.listPackages(
        branchId: _branch.selectedBranchId,
      );
    } catch (_) {
      _showLoadError('Не удалось загрузить пакеты. Попробуйте позже.');
      return;
    }

    if (packages.isEmpty) {
      _showLoadError('Для выбранного филиала пока нет опубликованных пакетов.');
      return;
    }

    if (!mounted) {
      return;
    }

    final selectedPackageId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: figmaBackground,
      builder: (context) => _SelectionSheet<BirthdayPackage>(
        title: 'Выберите пакет',
        items: packages,
        currentId: _birthdayController.selectedPackageId,
        titleBuilder: (item) => item.name,
        subtitleBuilder: (item) => '${item.priceLabel} • ${item.guestLabel}',
        itemIdBuilder: (item) => item.id,
      ),
    );

    if (selectedPackageId == null) {
      return;
    }

    final selectedPackage = packages.firstWhere(
      (item) => item.id == selectedPackageId,
    );
    _birthdayController.updateSelectedPackage(
      selectedPackageId,
      selectedPackage: selectedPackage,
    );
  }

  Future<void> _showChildPicker() async {
    final controller = _children;
    if (controller.status == ChildrenStatus.loading) {
      await controller.load();
    }
    final children = controller.children;
    if (children.isEmpty) {
      _showLoadError('Ребёнка можно указать позже — заявка не заблокирована.');
      return;
    }
    if (!mounted) return;
    final selectedId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: figmaBackground,
      builder: (context) => _SelectionSheet<Child>(
        title: 'Для какого ребёнка праздник?',
        items: children,
        currentId: _birthdayController.selectedChild?.id,
        titleBuilder: (child) => child.name,
        subtitleBuilder: (child) =>
            'День рождения: ${_birthdayController.formatDate(child.birthDate)}',
        itemIdBuilder: (child) => child.id,
      ),
    );
    if (selectedId == null) return;
    _birthdayController.updateSelectedChild(
      children.firstWhere((child) => child.id == selectedId),
    );
  }

  void _showLoadError(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

class _RequestSuccessView extends StatefulWidget {
  const _RequestSuccessView({
    super.key,
    required this.branch,
    required this.selectedPackage,
    required this.selectedDate,
    required this.type,
    required this.submission,
    this.description,
    required this.onBackHome,
    required this.onCreateAnother,
  });

  final BranchOption branch;
  final BirthdayPackage? selectedPackage;
  final DateTime? selectedDate;
  final RequestType type;
  final BirthdayRequestSubmission submission;
  final String? description;
  final VoidCallback onBackHome;
  final VoidCallback onCreateAnother;

  @override
  State<_RequestSuccessView> createState() => _RequestSuccessViewState();
}

class _RequestSuccessViewState extends State<_RequestSuccessView> {
  @override
  void initState() {
    super.initState();
    // The success view only exists after the backend confirmed the request.
    BBHaptics.success();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return Stack(
      children: [
        SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(l.t(widget.type.successTitle, 'Өтінім қабылданды'),
                  style: figmaText(28, 34,
                      figmaIsDark(context) ? figmaDarkHeading : figmaPurple)),
              const SizedBox(height: 12),
              Text(widget.description ?? widget.type.successDescription,
                  style: figmaText(16, 22, figmaColor(context, figmaMuted),
                      nunito: true)),
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: figmaSurface(context),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xffd9ccf5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SuccessRow(
                        label: l.t('Филиал', 'Бөлімше'),
                        value: widget.branch.name),
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: l.t('Пакет', 'Пакет'),
                      value: widget.selectedPackage?.name ??
                          l.t('Менеджер поможет подобрать',
                              'Менеджер таңдауға көмектеседі'),
                    ),
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: l.t('Дата', 'Күн'),
                      value: widget.selectedDate == null
                          ? l.t('Дата пока не выбрана', 'Күн әлі таңдалмаған')
                          : _formatSuccessDate(widget.selectedDate!),
                    ),
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: l.t('Номер заявки', 'Өтінім нөмірі'),
                      value: widget.submission.requestId,
                    ),
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: l.t('Следующий шаг', 'Келесі қадам'),
                      value: widget.submission.nextStep,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              FigmaFooter(
                  label: l.t('На главную', 'Басты бетке'),
                  onPressed: widget.onBackHome),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: widget.onCreateAnother,
                  child: Text(
                    widget.selectedPackage == null
                        ? widget.type.createAnotherLabel
                        : 'Оставить еще одну заявку по этому пакету',
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Violet success header: Boom celebrates a sent request. The text keeps the
/// request wording ("заявка", not "бронь") supplied by the request type.
String _formatSuccessDate(DateTime value) {
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '$day.$month.${value.year}';
}

class _ContactRequestSuccessView extends StatefulWidget {
  const _ContactRequestSuccessView({
    super.key,
    required this.submission,
    this.description,
    this.contextLabel,
    required this.onBackHome,
    required this.onCreateAnother,
  });

  final ContactRequestSubmission submission;
  final String? description;
  final String? contextLabel;
  final VoidCallback onBackHome;
  final VoidCallback onCreateAnother;

  @override
  State<_ContactRequestSuccessView> createState() =>
      _ContactRequestSuccessViewState();
}

class _ContactRequestSuccessViewState
    extends State<_ContactRequestSuccessView> {
  @override
  void initState() {
    super.initState();
    BBHaptics.success();
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        widget.onBackHome();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _RequestStatusBanner(
                title: widget.submission.type.successTitle,
                description: widget.description ??
                    widget.submission.type.successDescription,
                backgroundColor: const Color(0xffe5f3eb),
                foregroundColor: const Color(0xff167446),
                icon: Icons.check_circle_rounded,
              ),
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xfffafafa),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xffd9ccf5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _SuccessRow(
                      label: 'Тип обращения',
                      value: widget.submission.type.label,
                    ),
                    if (widget.contextLabel != null) ...[
                      const SizedBox(height: 12),
                      _SuccessRow(
                        label: 'Контекст',
                        value: widget.contextLabel!,
                      ),
                    ],
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: 'Номер заявки',
                      value: widget.submission.requestId,
                    ),
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: 'Статус',
                      value: widget.submission.status.label,
                    ),
                    const SizedBox(height: 12),
                    _SuccessRow(
                      label: 'Следующий шаг',
                      value: widget.description ??
                          'Менеджер свяжется с вами и поможет с вопросом по филиалу или формату праздника.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              FigmaFooter(label: 'На главную', onPressed: widget.onBackHome),
              const SizedBox(height: 8),
              Center(
                child: TextButton(
                  onPressed: widget.onCreateAnother,
                  child: Text(widget.submission.type.createAnotherLabel),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SelectionSheet<T> extends StatelessWidget {
  const _SelectionSheet({
    required this.title,
    required this.items,
    required this.currentId,
    required this.titleBuilder,
    required this.subtitleBuilder,
    required this.itemIdBuilder,
  });

  final String title;
  final List<T> items;
  final String? currentId;
  final String Function(T item) titleBuilder;
  final String Function(T item) subtitleBuilder;
  final String Function(T item) itemIdBuilder;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: figmaText(22, 28, figmaPurple)),
              const SizedBox(height: 16),
              for (final item in items)
                FigmaRow(
                  title: titleBuilder(item),
                  subtitle: subtitleBuilder(item),
                  trailing: itemIdBuilder(item) == currentId
                      ? const Icon(Icons.check, color: figmaPurple)
                      : null,
                  onTap: () => Navigator.of(context).pop(itemIdBuilder(item)),
                ),
            ],
          ),
        ),
      );
}

class _RequestStatusBanner extends StatelessWidget {
  const _RequestStatusBanner({
    required this.title,
    required this.description,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.icon,
  });

  final String title;
  final String description;
  final Color backgroundColor;
  final Color foregroundColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foregroundColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: figmaText(20, 26, foregroundColor),
                ),
                const SizedBox(height: 4),
                Text(description,
                    style: figmaText(15, 21, figmaMuted, nunito: true)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SuccessRow extends StatelessWidget {
  const _SuccessRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: figmaText(14, 20, figmaColor(context, figmaMuted),
                nunito: true)),
        const SizedBox(height: 4),
        Text(value, style: figmaText(18, 24, figmaColor(context, figmaInk))),
      ],
    );
  }
}

/// Shown instead of the forms while request delivery to the CRM is not
/// accepted (see [AppEnvironment.requestFormsEnabled]). Russian copy is used
/// for both locales until a native Kazakh review approves a translation.
class _RequestFormsUnavailable extends StatelessWidget {
  const _RequestFormsUnavailable();

  @override
  Widget build(BuildContext context) {
    return FigmaScreen(
      title: 'Заявка',
      onBack: () => popNestedOrHome(context),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            'Онлайн-заявки скоро появятся. Пока свяжитесь с нами по телефону '
            'или загляните в Boom Bala.',
            textAlign: TextAlign.center,
            style: figmaText(17, 24, figmaInk, nunito: true),
          ),
        ),
      ),
    );
  }
}
