import 'package:flutter/material.dart';
import '../../../children/presentation/widgets/guardian_consent_checkbox.dart';
import '../../../../core/l10n/app_l10n.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import 'package:flutter/services.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import '../../../../core/design_system/widgets/glass_app_bar.dart';
import '../../../../core/design_system/widgets/glass_card.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../children/domain/child.dart';
import '../../domain/onboarding_repository.dart';
import '../controllers/onboarding_controller.dart';

/// Short, parent-focused family setup shown after authentication for accounts
/// that have not completed onboarding yet.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, this.controller, this.onSignOut});

  final OnboardingController? controller;

  /// Leaves onboarding by signing out. Defaults to the app auth controller.
  final Future<void> Function()? onSignOut;

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  static const _consentVersion = AppEnvironment.privacyConsentVersion;

  late final OnboardingController _controller;
  final _parentNameController = TextEditingController();
  final List<_ChildFormState> _children = [];
  int _step = 0;
  bool _consentAccepted = false;
  bool _guardianConsent = false;
  String? _error;

  // High-level progress stays fixed even when the family has several
  // children: Welcome → Profile → Family → Consent.
  static const _finalStep = 3;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? ServiceRegistry.onboardingController;
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _parentNameController.dispose();
    for (final child in _children) {
      child.dispose();
    }
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  // The user may not want to finish setup on this account (wrong account,
  // shared device). Without this the only way out was killing the app.
  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final c = SKTheme.of(dialogContext).colors;
        return AlertDialog(
          title: const Text('Выйти из аккаунта?'),
          content: const Text('На этом устройстве понадобится снова войти.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text('Выйти', style: TextStyle(color: c.danger)),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final signOut =
        widget.onSignOut ?? ServiceRegistry.mobileAuthController.logout;
    await signOut();
  }

  void _back() {
    if (_step == 0) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _step = (!AppEnvironment.familyEnabled && _step == _finalStep)
          ? 1
          : _step - 1;
      _error = null;
    });
  }

  void _next() {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);

    if (_step == 0) {
      if (!AppEnvironment.familyEnabled) {
        // Adult flow: nothing more to collect (name and acceptances were
        // sent with the registration); just complete onboarding.
        _submit();
        return;
      }
      setState(() => _step = 1);
      return;
    }
    if (_step == 1) {
      if (_parentNameController.text.trim().isEmpty) {
        setState(
          () => _error = AppL10n.of(
            context,
          ).t('Введите ваше имя.', 'Атыңызды енгізіңіз.'),
        );
        return;
      }
      setState(() => _step = AppEnvironment.familyEnabled ? 2 : _finalStep);
      return;
    }
    if (_step == 2) {
      setState(() => _step = _finalStep);
      return;
    }
    _submit();
  }

  Future<void> _addChild() async {
    final result = await _showChildEditor();
    if (result == null || !mounted) return;
    setState(() {
      _children.add(result.toFormState());
      _error = null;
    });
  }

  Future<void> _editChild(int index) async {
    final result = await _showChildEditor(initial: _children[index]);
    if (result == null || !mounted) return;
    final old = _children[index];
    final updated = result.toFormState();
    setState(() {
      _children[index] = updated;
      _error = null;
    });
    old.dispose();
  }

  void _removeChild(int index) {
    final removed = _children.removeAt(index);
    removed.dispose();
    setState(() => _error = null);
  }

  Future<_ChildDraftResult?> _showChildEditor({_ChildFormState? initial}) {
    return showDialog<_ChildDraftResult>(
      context: context,
      builder: (context) => _ChildEditorDialog(initial: initial),
    );
  }

  Future<void> _submit() async {
    if (AppEnvironment.familyEnabled && !_consentAccepted) {
      setState(
        () => _error = AppL10n.of(context).t(
          'Подтвердите согласие, чтобы продолжить.',
          'Жалғастыру үшін келісімді растаңыз.',
        ),
      );
      return;
    }

    if (_children.isNotEmpty && !_guardianConsent) {
      setState(
        () => _error = AppL10n.of(context).t(
          'Подтвердите согласие родителя или законного представителя.',
          'Ата-ананың немесе заңды өкілдің келісімін растаңыз.',
        ),
      );
      return;
    }

    final drafts = [
      for (final child in _children)
        OnboardingChildDraft(
          name: child.name.text.trim(),
          birthDate: child.birthDate!,
          gender: child.gender,
        ),
    ];

    final success = await _controller.complete(
      firstName: _parentNameController.text.trim(),
      children: drafts,
      privacyConsentVersion: _consentVersion,
      childConsentVersion:
          _children.isEmpty ? null : AppEnvironment.childConsentVersion,
    );
    if (!mounted) return;
    if (success) {
      // The completion response contains the exact profile and children just
      // persisted. Hydrate shared controllers before Home/Profile can render
      // an empty or stale state while their normal refresh is in flight.
      final completion = _controller.completion;
      if (completion != null &&
          identical(_controller, ServiceRegistry.onboardingController)) {
        ServiceRegistry.profileController.hydrate(completion.profile);
        ServiceRegistry.childrenController.hydrate(completion.children);
      }
      Navigator.of(
        context,
      ).pushNamedAndRemoveUntil(AppRoutes.home, (_) => false);
    } else {
      setState(
        () => _error = _controller.errorMessage ??
            'Не удалось сохранить профиль. Попробуйте ещё раз.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSubmitting = _controller.isSubmitting;
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (_, __) {
        if (!isSubmitting) _back();
      },
      child: Scaffold(
        backgroundColor: SKTheme.of(context).colors.bg,
        body: _step == 0
            ? _welcomeBody(context, isSubmitting)
            : _stepBody(context, isSubmitting),
      ),
    );
  }

  Widget _welcomeBody(BuildContext context, bool isSubmitting) {
    final c = SKTheme.of(context).colors;
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.8);
    final slabHeight = (MediaQuery.sizeOf(context).height * 0.5 / textScale)
        .clamp(200.0, 480.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Column(
        children: [
          Stack(
            children: [
              BBHeroSlab(height: slabHeight, pose: BBMascotPose.beckonWalk),
              const SafeArea(
                bottom: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    SKSpacing.x5,
                    SKSpacing.x3,
                    0,
                    0,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.all(Radius.circular(18)),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: BBLogo(height: 32),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SKSpacing.x5,
                  SKSpacing.x5,
                  SKSpacing.x5,
                  SKSpacing.x5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppL10n.of(context).t(
                                'Добро пожаловать\nв Boom Bala',
                                'Boom Bala-ға\nқош келдіңіз',
                              ),
                              style: SKTextStyles.d2.copyWith(
                                color: SKColors.grape800,
                              ),
                            ),
                            const SizedBox(height: SKSpacing.x3),
                            Text(
                              AppL10n.of(context).t(
                                AppEnvironment.familyEnabled
                                    ? 'Настроим профиль семьи — это поможет быстрее оформлять посещения и праздники.'
                                    : 'Осталось подтвердить согласие — и можно пользоваться приложением.',
                                AppEnvironment.familyEnabled
                                    ? 'Отбасы профилін баптайық: бұл келулер мен мерекелерді жылдам рәсімдеуге көмектеседі.'
                                    : 'Келісімді растау қалды — содан кейін қолданбаны пайдалана аласыз.',
                              ),
                              style: SKTextStyles.bodyL.copyWith(
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    PrimaryButton(
                      label: AppL10n.of(context).t('Продолжить', 'Жалғастыру'),
                      onPressed: isSubmitting ? null : _next,
                    ),
                    const SizedBox(height: SKSpacing.x2),
                    Center(
                      child: TextButton(
                        onPressed: isSubmitting ? null : _signOut,
                        // Same Russian copy as the profile logout; Kazakh
                        // text pending native review.
                        child: const Text('Выйти из аккаунта'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepBody(BuildContext context, bool isSubmitting) {
    final c = SKTheme.of(context).colors;
    return SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SKSpacing.x5,
              SKSpacing.x3,
              SKSpacing.x5,
              0,
            ),
            child: Row(
              children: [
                GlassIconButton(
                  icon: Icons.arrow_back_rounded,
                  tooltip: 'Назад',
                  onPressed: isSubmitting ? null : _back,
                ),
                const SizedBox(width: SKSpacing.x4),
                Expanded(
                  child: Row(
                    children: [
                      for (var i = 1;
                          i <= (AppEnvironment.familyEnabled ? _finalStep : 2);
                          i++) ...[
                        Expanded(
                          child: AnimatedContainer(
                            duration: SKMotion.base,
                            height: 8,
                            decoration: BoxDecoration(
                              color: i <= (_step == _finalStep ? 3 : _step)
                                  ? c.cta
                                  : c.accentSoft,
                              borderRadius: BorderRadius.circular(
                                SKRadius.pill,
                              ),
                            ),
                          ),
                        ),
                        if (i < _finalStep) const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                SKSpacing.x5,
                SKSpacing.x6,
                SKSpacing.x5,
                SKSpacing.x6,
              ),
              child: _buildStep(context),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: SKSpacing.x5),
              child: Text(
                _error!,
                textAlign: TextAlign.center,
                style: SKTextStyles.body.copyWith(color: c.danger),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              SKSpacing.x5,
              SKSpacing.x3,
              SKSpacing.x5,
              SKSpacing.x5,
            ),
            child: PrimaryButton(
              label: _step == _finalStep
                  ? AppL10n.of(
                      context,
                    ).t('Сохранить и продолжить', 'Сақтап, жалғастыру')
                  : AppL10n.of(context).t('Далее', 'Әрі қарай'),
              onPressed: isSubmitting ? null : _next,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep(BuildContext context) {
    switch (_step) {
      case 0:
      case 1:
        return _parent(context);
      case 2:
        return _family(context);
      default:
        return _consent(context);
    }
  }

  Widget _parent(BuildContext context) {
    return _section(
      context,
      eyebrow: AppL10n.of(context).t(
        AppEnvironment.familyEnabled ? 'Шаг 1 из 3' : 'Шаг 1 из 2',
        AppEnvironment.familyEnabled ? '1-қадам / 3' : '1-қадам / 2',
      ),
      title: AppL10n.of(context).t('Как вас зовут?', 'Сізді қалай атайды?'),
      child: TextField(
        controller: _parentNameController,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        maxLength: 50,
        decoration: InputDecoration(
          labelText: AppL10n.of(context).t('Имя', 'Аты'),
        ),
      ),
    );
  }

  Widget _family(BuildContext context) {
    return _section(
      context,
      eyebrow: AppL10n.of(context).t('Шаг 2 из 3', '2-қадам / 3'),
      title: AppL10n.of(
        context,
      ).t('Расскажите о семье', 'Отбасыңыз туралы айтыңыз'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppL10n.of(context).t(
              'Даты рождения помогают не пропускать важные события, а данные '
                  'ребёнка упрощают заявку на праздник.',
              'Туған күндер маңызды оқиғаларды жіберіп алмауға, ал бала деректері мереке өтінімін жеңілдетуге көмектеседі.',
            ),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: SKSpacing.x5),
          if (_children.isEmpty)
            Text(
              AppL10n.of(context).t(
                'Детей пока можно не добавлять — это можно сделать позже в профиле.',
                'Балаларды әзірге қоспауға болады — мұны кейін профильде жасауға болады.',
              ),
              style: Theme.of(context).textTheme.bodyMedium,
            )
          else
            for (var index = 0; index < _children.length; index++) ...[
              _childCard(context, _children[index], index),
              const SizedBox(height: SKSpacing.x3),
            ],
          BBPillButton(
            onPressed: _addChild,
            icon: Icons.add_rounded,
            variant: BBButtonVariant.outline,
            size: SKButtonSize.md,
            label: _children.isEmpty
                ? AppL10n.of(context).t('Добавить ребёнка', 'Бала қосу')
                : AppL10n.of(
                    context,
                  ).t('Добавить ещё ребёнка', 'Тағы бала қосу'),
          ),
          if (_children.isEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _next,
                child: Text(
                  AppL10n.of(context).t('Сделать позже', 'Кейінірек'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _childCard(BuildContext context, _ChildFormState child, int index) {
    final date = child.birthDate == null
        ? ''
        : MaterialLocalizations.of(context).formatMediumDate(child.birthDate!);
    final gender = switch (child.gender) {
      ChildGender.male => 'Мальчик',
      ChildGender.female => 'Девочка',
      ChildGender.unspecified => null,
    };
    return SolidCard(
      child: Padding(
        padding: EdgeInsets.zero,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    child.name.text,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: SKSpacing.x1),
                  Text(
                    [
                      date,
                      if (gender != null) gender,
                    ].where((e) => e.isNotEmpty).join(' · '),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Действия',
              onSelected: (value) {
                if (value == 'edit') _editChild(index);
                if (value == 'delete') _removeChild(index);
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('Изменить')),
                PopupMenuItem(value: 'delete', child: Text('Удалить')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _consent(BuildContext context) {
    return _section(
      context,
      eyebrow: AppL10n.of(context).t(
        AppEnvironment.familyEnabled ? 'Шаг 3 из 3' : 'Шаг 2 из 2',
        AppEnvironment.familyEnabled ? '3-қадам / 3' : '2-қадам / 2',
      ),
      title: AppL10n.of(context).t('Почти готово', 'Дерлік дайын'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppL10n.of(context).t(
              AppEnvironment.familyEnabled
                  ? 'Подтвердите согласие на обработку данных профиля семьи, чтобы завершить настройку.'
                  : 'Подтвердите согласие на обработку персональных данных, чтобы завершить настройку.',
              AppEnvironment.familyEnabled
                  ? 'Баптауды аяқтау үшін отбасы профилінің деректерін өңдеуге келісіміңізді растаңыз.'
                  : 'Баптауды аяқтау үшін жеке деректерді өңдеуге келісіміңізді растаңыз.',
            ),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: SKSpacing.x4),
          CheckboxListTile(
            value: _consentAccepted,
            onChanged: (value) =>
                setState(() => _consentAccepted = value ?? false),
            title: Text(
              AppL10n.of(context).t(
                'Я согласен(а) на обработку персональных данных',
                'Жеке деректерімді өңдеуге келісемін',
              ),
            ),
            subtitle: _privacyPolicySubtitle(),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
          ),
          if (_children.isNotEmpty)
            GuardianConsentCheckbox(
              value: _guardianConsent,
              onChanged: (v) => setState(() => _guardianConsent = v),
            ),
        ],
      ),
    );
  }

  Widget? _privacyPolicySubtitle() {
    final policyUrl = AppEnvironment.legalUrl(
      privacy: true,
      kk: AppL10n.of(context).isKk,
    );
    // No draft/placeholder text: production builds require a real URL.
    if (policyUrl.isEmpty) return null;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Ознакомьтесь с '),
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse(policyUrl),
            mode: LaunchMode.externalApplication,
          ),
          child: const Text('политикой конфиденциальности'),
        ),
        const Text(' перед продолжением.'),
      ],
    );
  }

  Widget _section(
    BuildContext context, {
    required String eyebrow,
    required String title,
    required Widget child,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 24,
              height: 3,
              decoration: BoxDecoration(
                color: SKTheme.of(context).colors.sun,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              eyebrow,
              style: SKTextStyles.eyebrow.copyWith(
                color: SKColors.grape600,
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: SKSpacing.x3),
        Text(title, style: SKTextStyles.d2.copyWith(color: SKColors.grape800)),
        const SizedBox(height: SKSpacing.x6),
        child,
      ],
    );
  }
}

class _ChildFormState {
  _ChildFormState({
    String? name,
    this.birthDate,
    this.gender = ChildGender.unspecified,
  }) {
    this.name.text = name ?? '';
  }

  final TextEditingController name = TextEditingController();
  DateTime? birthDate;
  ChildGender gender;

  void dispose() => name.dispose();
}

class _ChildDraftResult {
  const _ChildDraftResult({
    required this.name,
    required this.birthDate,
    required this.gender,
  });

  final String name;
  final DateTime birthDate;
  final ChildGender gender;

  _ChildFormState toFormState() =>
      _ChildFormState(name: name, birthDate: birthDate, gender: gender);
}

class _ChildEditorDialog extends StatefulWidget {
  const _ChildEditorDialog({this.initial});

  final _ChildFormState? initial;

  @override
  State<_ChildEditorDialog> createState() => _ChildEditorDialogState();
}

class _ChildEditorDialogState extends State<_ChildEditorDialog> {
  late final TextEditingController _nameController;
  late DateTime? _birthDate = widget.initial?.birthDate;
  late ChildGender _gender = widget.initial?.gender ?? ChildGender.unspecified;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.initial?.name.text ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickBirthDate() async {
    final now = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 5, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: 'Дата рождения',
      cancelText: 'Отмена',
      confirmText: 'Выбрать',
    );
    if (picked != null && mounted) {
      setState(() => _birthDate = DateUtils.dateOnly(picked));
    }
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Введите имя ребёнка.');
      return;
    }
    if (_birthDate == null) {
      setState(() => _error = 'Укажите дату рождения.');
      return;
    }
    Navigator.of(context).pop(
      _ChildDraftResult(name: name, birthDate: _birthDate!, gender: _gender),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.initial == null
            ? AppL10n.of(context).t('Добавить ребёнка', 'Бала қосу')
            : 'Изменить данные',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Имя ребёнка'),
            ),
            InkWell(
              onTap: _pickBirthDate,
              borderRadius: BorderRadius.circular(SKRadius.md),
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Дата рождения'),
                child: Text(
                  _birthDate == null
                      ? 'Выберите дату'
                      : MaterialLocalizations.of(
                          context,
                        ).formatMediumDate(_birthDate!),
                ),
              ),
            ),
            const SizedBox(height: SKSpacing.x4),
            Text(
              'Пол (необязательно)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: SKSpacing.x2),
            Wrap(
              spacing: SKSpacing.x2,
              children: [
                _genderChoice(ChildGender.male, 'Мальчик'),
                _genderChoice(ChildGender.female, 'Девочка'),
                _genderChoice(ChildGender.unspecified, 'Не указывать'),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: SKSpacing.x3),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(onPressed: _save, child: const Text('Сохранить')),
      ],
    );
  }

  Widget _genderChoice(ChildGender value, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _gender == value,
      onSelected: (_) => setState(() => _gender = value),
    );
  }
}
