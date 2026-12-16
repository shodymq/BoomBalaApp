import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../../children/presentation/widgets/guardian_consent_checkbox.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/widgets/bb_brand.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import '../avatar_pick_flow.dart';

import '../../../../app/config/app_environment.dart';
import '../../../auth/presentation/widgets/phone_otp_panel.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/star_kids_root_navigation.dart';
import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/glass_app_bar.dart';
import '../../../../core/design_system/widgets/glass_bottom_sheet.dart';
import '../../../../core/design_system/widgets/glass_card.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/design_system/widgets/star_kids_input_field.dart';
import '../../../../core/design_system/widgets/star_kids_motion.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/settings/app_settings_controller.dart';
import '../../../branches/domain/branch_option.dart';
import '../../../children/domain/child.dart';
import '../../../children/presentation/controllers/children_controller.dart';
import '../../../notifications/domain/notification_permission_status.dart';
import '../../../notifications/presentation/controllers/mobile_notifications_controller.dart';
import '../../../request_history/domain/request_history_item.dart';
import '../../../loyalty/presentation/controllers/loyalty_controller.dart';
import '../../../loyalty/presentation/pages/loyalty_page.dart';
import '../../../account_deletion/presentation/account_deletion_page.dart';
import '../../../security/presentation/widgets/security_center_entry.dart';
import '../../domain/user_profile.dart';
import '../controllers/profile_controller.dart';
import '../widgets/profile_section_card.dart';
import '../widgets/profile_shimmer.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    this.controller,
    this.notificationsController,
    this.childrenControllerOverride,
    this.settingsControllerOverride,
    this.selectedBranchOverride,
    this.onOpenBranchSelection,
    this.onOpenAllRequests,
    this.onLogout,
    this.appVersionOverride,
    this.loyaltyControllerOverride,
  });

  final ProfileController? controller;
  final MobileNotificationsController? notificationsController;
  final ChildrenController? childrenControllerOverride;
  final AppSettingsController? settingsControllerOverride;
  final BranchOption? selectedBranchOverride;
  final VoidCallback? onOpenBranchSelection;
  final VoidCallback? onOpenAllRequests;
  final Future<void> Function()? onLogout;
  final String? appVersionOverride;
  final LoyaltyController? loyaltyControllerOverride;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final ProfileController _controller;
  late final MobileNotificationsController _notificationsController;
  late final ChildrenController _childrenController;
  late final AppSettingsController _settingsController;
  late final LoyaltyController _loyaltyController;

  final _firstNameTextController = TextEditingController();
  final _lastNameTextController = TextEditingController();
  final _emailTextController = TextEditingController();

  bool _didInitTextControllers = false;
  bool _isEditingPersonalData = false;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? ServiceRegistry.profileController;
    _notificationsController = widget.notificationsController ??
        ServiceRegistry.mobileNotificationsController;
    _childrenController =
        widget.childrenControllerOverride ?? ServiceRegistry.childrenController;
    _settingsController = widget.settingsControllerOverride ??
        ServiceRegistry.appSettingsController;
    _loyaltyController =
        widget.loyaltyControllerOverride ?? ServiceRegistry.loyaltyController;

    unawaited(_controller.load());
    unawaited(_notificationsController.bootstrap());
    if (AppEnvironment.familyEnabled) unawaited(_childrenController.load());
    if (AppEnvironment.loyaltyVisible) unawaited(_loyaltyController.load());

    _controller.addListener(_syncTextControllers);
  }

  @override
  void dispose() {
    _controller.removeListener(_syncTextControllers);
    _firstNameTextController.dispose();
    _lastNameTextController.dispose();
    _emailTextController.dispose();
    super.dispose();
  }

  void _syncTextControllers() {
    if (_controller.status != ProfileViewStatus.success) {
      _didInitTextControllers = false;
      return;
    }
    if (!_didInitTextControllers) {
      _didInitTextControllers = true;
      _firstNameTextController.text = _controller.firstNameDraft;
      _lastNameTextController.text = _controller.lastNameDraft;
      _emailTextController.text = _controller.emailDraft;
    }
  }

  BranchOption get _selectedBranch =>
      widget.selectedBranchOverride ??
      ServiceRegistry.selectedBranchController.selectedBranch;

  Future<void> _handleLogout() async {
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
    if (widget.onLogout != null) {
      await widget.onLogout!();
    } else {
      await ServiceRegistry.mobileAuthController.logout();
    }
  }

  void _handleOpenBranchSelection() {
    if (widget.onOpenBranchSelection != null) {
      widget.onOpenBranchSelection!();
    } else {
      Navigator.of(context).pushNamed(AppRoutes.branchSelection);
    }
  }

  void _handleOpenAllRequests() {
    if (widget.onOpenAllRequests != null) {
      widget.onOpenAllRequests!();
    } else {
      Navigator.of(context).pushNamed(AppRoutes.myRequests);
    }
  }

  Future<void> _pickAndUploadAvatar() async {
    final result = await pickAndCropAvatar(
      pickImagePath: () async {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        return picked?.path;
      },
      cropImagePath: (sourcePath) async {
        final cropped = await ImageCropper().cropImage(
          sourcePath: sourcePath,
          aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
          uiSettings: [
            AndroidUiSettings(
              toolbarTitle: 'Обрезать фото',
              cropStyle: CropStyle.circle,
              lockAspectRatio: true,
            ),
            IOSUiSettings(title: 'Обрезать фото', aspectRatioLockEnabled: true),
          ],
        );
        return cropped?.path;
      },
      readBytes: (path) => XFile(path).readAsBytes(),
    );
    if (!mounted) return;

    switch (result.outcome) {
      case AvatarPickOutcome.cancelled:
        return;
      case AvatarPickOutcome.failed:
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть фото. Попробуйте ещё раз.'),
          ),
        );
        return;
      case AvatarPickOutcome.selected:
        await _controller.uploadAvatar(
          result.bytes!,
          result.fileName!,
          result.contentType!,
        );
    }
  }

  Future<void> _handleDeleteAvatar() async {
    await _controller.deleteAvatar();
  }

  Future<void> _handleSave() async {
    await _controller.saveChanges();
    if (mounted && _controller.errorMessage == null) {
      setState(() => _isEditingPersonalData = false);
    }
  }

  void _cancelPersonalDataEditing() {
    final profile = _controller.profile;
    _firstNameTextController.text = profile?.firstName ?? '';
    _lastNameTextController.text = profile?.lastName ?? '';
    _emailTextController.text = profile?.email ?? '';
    _controller.updateFirstName(_firstNameTextController.text);
    _controller.updateLastName(_lastNameTextController.text);
    setState(() => _isEditingPersonalData = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);

    return Scaffold(
      appBar: GlassAppBar(
        leading: const SizedBox(width: 44),
        title: Center(
          child: Text(
            l.profileTitle,
            style: SKTextStyles.h2.copyWith(color: SKColors.grape800),
          ),
        ),
        trailing: const SizedBox(width: 44),
      ),
      bottomNavigationBar: const StarKidsRootNavigation(current: 'profile'),
      body: AnimatedBuilder(
        animation: Listenable.merge([
          _controller,
          _notificationsController,
          _childrenController,
          _settingsController,
          _loyaltyController,
        ]),
        builder: (context, _) {
          return switch (_controller.status) {
            ProfileViewStatus.loading => const ProfileLoadingSkeleton(),
            ProfileViewStatus.error => _buildErrorState(context),
            ProfileViewStatus.empty ||
            ProfileViewStatus.success =>
              _buildContent(context),
          };
        },
      ),
    );
  }

  Widget _buildErrorState(BuildContext context) {
    final l = AppL10n.of(context);
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(SKSpacing.x6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, color: c.danger, size: 48),
            const SizedBox(height: SKSpacing.x4),
            Text(
              l.profileLoadError,
              style: textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: SKSpacing.x2),
            Text(
              _controller.errorMessage ?? l.profileLoadErrorHint,
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: SKSpacing.x5),
            PrimaryButton(label: l.retry, onPressed: _controller.retry),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final profile = _controller.profile;
    final l = AppL10n.of(context);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        SKSpacing.x4,
        SKSpacing.x4,
        SKSpacing.x4,
        MediaQuery.viewPaddingOf(context).bottom + 88,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ProfileHeaderCard(
            profile: profile,
            isUploadingAvatar: _controller.isUploadingAvatar,
            onPickAvatar: _pickAndUploadAvatar,
            onDeleteAvatar:
                (profile?.hasAvatar ?? false) ? _handleDeleteAvatar : null,
          ),
          const SizedBox(height: SKSpacing.x4),
          _StatRow(
            controller: _controller,
            childrenController: _childrenController,
            loyaltyController: _loyaltyController,
          ),
          if (AppEnvironment.loyaltyVisible) ...[
            const SizedBox(height: SKSpacing.x2),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const ValueKey('profile-open-loyalty'),
                onPressed: _openLoyalty,
                icon: const Icon(Icons.stars_rounded),
                label: const Text('Открыть бонусы'),
              ),
            ),
          ],
          if (_controller.errorMessage != null) ...[
            const SizedBox(height: SKSpacing.x4),
            _InlineErrorBanner(
              message: _controller.errorMessage!,
              onDismiss: _controller.clearError,
            ),
          ],
          if (_childrenController.deleteErrorMessage != null) ...[
            const SizedBox(height: SKSpacing.x4),
            _InlineErrorBanner(
              message: _childrenController.deleteErrorMessage!,
              onDismiss: _childrenController.clearDeleteError,
            ),
          ],
          if (AppEnvironment.familyEnabled &&
              _childrenController.todaysBirthdays.isNotEmpty) ...[
            const SizedBox(height: SKSpacing.x5),
            for (final child in _childrenController.todaysBirthdays)
              _BirthdayReminderBanner(child: child),
          ],
          const SizedBox(height: SKSpacing.x4),
          StarKidsContentSwitcher(child: _buildPersonalDataSection(context)),
          const SizedBox(height: SKSpacing.x4),
          if (AppEnvironment.familyEnabled) ...[
            _buildChildrenSection(context),
            const SizedBox(height: SKSpacing.x4),
          ],
          _buildBranchSection(context),
          const SizedBox(height: SKSpacing.x4),
          if (AppEnvironment.requestFormsEnabled) ...[
            _buildRequestsSection(context),
            const SizedBox(height: SKSpacing.x5),
          ] else
            const SizedBox(height: SKSpacing.x1),
          _buildSettingsSection(context),
          const SizedBox(height: SKSpacing.x6),
          _buildFooter(context, l),
          const SizedBox(height: SKSpacing.x5),
        ],
      ),
    );
  }

  Future<void> _openLoyalty() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoyaltyPage(controller: _loyaltyController),
      ),
    );
  }

  Widget _buildPersonalDataSection(BuildContext context) {
    final l = AppL10n.of(context);
    return ProfileSectionCard(
      title: l.personalData,
      trailing: TextButton(
        onPressed: () {
          if (_isEditingPersonalData) {
            _cancelPersonalDataEditing();
          } else {
            setState(() => _isEditingPersonalData = true);
          }
        },
        child: Text(_isEditingPersonalData ? l.cancel : 'Изменить →'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_isEditingPersonalData) ...[
            _ReadOnlyProfileRow(
              label: 'Имя',
              value: _controller.profile?.firstName ?? '—',
            ),
            const SizedBox(height: SKSpacing.x3),
            _ReadOnlyProfileRow(
              label: 'Фамилия',
              value: _controller.profile?.lastName ?? '—',
            ),
            const SizedBox(height: SKSpacing.x3),
            _ReadOnlyProfileRow(
              label: l.email,
              value: _controller.profile?.email?.trim().isNotEmpty == true
                  ? _controller.profile!.email!
                  : AppL10n.of(context).t('Не указан', 'Көрсетілмеген'),
            ),
            if (AppEnvironment.whatsappOtpEnabled) ...[
              const SizedBox(height: SKSpacing.x3),
              _buildWhatsappRow(context, l),
            ],
          ] else ...[
            StarKidsInputField(
              controller: _firstNameTextController,
              label: l.firstName,
              errorText: _controller.firstNameError,
              onChanged: _controller.updateFirstName,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: SKSpacing.x3),
            StarKidsInputField(
              controller: _lastNameTextController,
              label: l.lastName,
              errorText: _controller.lastNameError,
              onChanged: _controller.updateLastName,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: SKSpacing.x3),
            StarKidsInputField(
              controller: _emailTextController,
              label: l.email,
              readOnly: true,
              // Same wording as the server's 422; Kazakh pending native review.
              helperText: 'Email меняется только в аккаунте Google или Apple.',
              keyboardType: TextInputType.emailAddress,
            ),
            const SizedBox(height: SKSpacing.x4),
            PrimaryButton(
              label: l.save,
              onPressed: (_controller.isSaving || !_controller.canSave)
                  ? null
                  : _handleSave,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildChildrenSection(BuildContext context) {
    return _ChildrenSection(controller: _childrenController);
  }

  Widget _buildBranchSection(BuildContext context) {
    final l = AppL10n.of(context);
    final branch = _selectedBranch;
    final textTheme = Theme.of(context).textTheme;

    return ProfileSectionCard(
      title: l.myBranch,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            branch.name,
            style: textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (branch.address.isNotEmpty) ...[
            const SizedBox(height: SKSpacing.x1),
            Text(branch.address, style: textTheme.bodyMedium),
          ],
          if (branch.workingHours.isNotEmpty) ...[
            const SizedBox(height: SKSpacing.x1),
            Text(branch.workingHours, style: textTheme.bodySmall),
          ],
          const SizedBox(height: SKSpacing.x3),
          SecondaryButton(
            label: l.changeBranch,
            onPressed: _handleOpenBranchSelection,
          ),
        ],
      ),
    );
  }

  Widget _buildRequestsSection(BuildContext context) {
    final l = AppL10n.of(context);
    final textTheme = Theme.of(context).textTheme;
    Widget content;

    switch (_controller.requestsStatus) {
      case ProfileRequestsStatus.loading:
        content = const Center(
          child: Padding(
            padding: EdgeInsets.all(SKSpacing.x4),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      case ProfileRequestsStatus.error:
        content = Builder(
          builder: (context) {
            final c = SKTheme.of(context).colors;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _controller.requestsErrorMessage ?? l.requestsLoadError,
                  style: textTheme.bodyMedium?.copyWith(color: c.danger),
                ),
                const SizedBox(height: SKSpacing.x3),
                SecondaryButton(
                  label: l.retry,
                  onPressed: _controller.loadRequestPreview,
                ),
              ],
            );
          },
        );
      case ProfileRequestsStatus.empty:
        content = Text(l.noRequests, style: textTheme.bodyMedium);
      case ProfileRequestsStatus.success:
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in _controller.previewRequests) ...[
              _RequestPreviewItem(item: item),
              const SizedBox(height: SKSpacing.x2),
            ],
            if (_controller.totalRequests > 3)
              Padding(
                padding: const EdgeInsets.only(top: SKSpacing.x1),
                child: Text(
                  l.moreRequests(_controller.totalRequests - 3),
                  style: textTheme.bodySmall,
                ),
              ),
          ],
        );
    }

    return ProfileSectionCard(
      title: l.myRequests,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          content,
          const SizedBox(height: SKSpacing.x3),
          SecondaryButton(
            label: l.allRequests,
            onPressed: _handleOpenAllRequests,
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsSection(BuildContext context) {
    final l = AppL10n.of(context);
    return ProfileSectionCard(
      title: l.settings,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Without push delivery the toggle would only ask for OS permission
          // and then send nothing, so it stays hidden while push is off.
          if (AppEnvironment.firebaseEnabled) ...[
            _NotificationToggleRow(
              notificationsController: _notificationsController,
            ),
            const Divider(height: SKSpacing.x4),
          ],
          _SettingsSelectionRow(
            title: l.language,
            value: _settingsController.locale == 'ru' ? l.langRu : l.langKk,
            onTap: () => _showLanguagePicker(context),
          ),
          const Divider(height: SKSpacing.x4),
          _SettingsSelectionRow(
            title: l.theme,
            value: _settingsController.isDark ? l.themeDark : l.themeLight,
            onTap: () => _showThemePicker(context),
          ),
          // Auth V2 only (absent otherwise): the one entry into security.
          if (AppEnvironment.phonePasswordV2Enabled) ...[
            const Divider(height: SKSpacing.x4),
            const SecurityCenterEntry(),
          ],
        ],
      ),
    );
  }

  Future<void> _showLanguagePicker(BuildContext context) async {
    final l = AppL10n.of(context);
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 52,
              title: Text(l.langRu),
              trailing: _settingsController.locale == 'ru'
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop('ru'),
            ),
            ListTile(
              minTileHeight: 52,
              title: Text(l.langKk),
              trailing: _settingsController.locale == 'kk'
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop('kk'),
            ),
          ],
        ),
      ),
    );
    if (selected != null) await _settingsController.setLocale(selected);
  }

  Future<void> _showThemePicker(BuildContext context) async {
    final l = AppL10n.of(context);
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 52,
              title: Text(l.themeLight),
              trailing: !_settingsController.isDark
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop(ThemeMode.light),
            ),
            ListTile(
              minTileHeight: 52,
              title: Text(l.themeDark),
              trailing: _settingsController.isDark
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.of(sheetContext).pop(ThemeMode.dark),
            ),
          ],
        ),
      ),
    );
    if (selected != null) await _settingsController.setThemeMode(selected);
  }

  /// Verified-phone ownership is explicit: a phone is attached to this account
  /// only after a code sent by WhatsApp to that number is confirmed here.
  Widget _buildWhatsappRow(BuildContext context, AppL10n l) {
    final phone = _controller.profile?.phone?.trim();
    if (phone != null && phone.isNotEmpty) {
      return _ReadOnlyProfileRow(label: 'WhatsApp', value: phone);
    }
    return Row(
      children: [
        Expanded(
          child: _ReadOnlyProfileRow(
            label: 'WhatsApp',
            value: l.t('Не привязан', 'Байланбаған'),
          ),
        ),
        TextButton(
          key: const ValueKey('profile-link-phone'),
          onPressed: () async {
            await showPhoneOtpSheet(
              context,
              title: l.t('Привязать номер', 'Нөмірді байлау'),
              hint: l.t(
                'Мы отправим код в WhatsApp. После подтверждения номер будет привязан к этому аккаунту.',
                'Кодты WhatsApp-қа жібереміз. Растағаннан кейін нөмір осы аккаунтқа байланады.',
              ),
              requestCode: (phone, locale) => ServiceRegistry
                  .phoneAccountRepository
                  .requestLinkCode(phone: phone, locale: locale),
              verifyCode: (challenge, code) async {
                await ServiceRegistry.phoneAccountRepository.verifyLink(
                  phone: challenge.phone,
                  verificationId: challenge.verificationId,
                  code: code,
                );
                await _controller.load();
              },
            );
          },
          child: Text(l.t('Привязать', 'Байлау')),
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context, AppL10n l) {
    final textTheme = Theme.of(context).textTheme;
    final version = widget.appVersionOverride ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Center(
          child: TextButton(
            onPressed: _handleLogout,
            child: Text(
              l.logout,
              style: TextStyle(color: SKTheme.of(context).colors.danger),
            ),
          ),
        ),
        Center(
          child: TextButton(
            key: const ValueKey('profile-delete-account'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const AccountDeletionPage(),
              ),
            ),
            child: Text(
              l.t('Удалить аккаунт', 'Аккаунтты жою'),
              style: textTheme.bodyMedium,
            ),
          ),
        ),
        if (version.isNotEmpty) ...[
          const SizedBox(height: SKSpacing.x2),
          Text(
            '${l.version} $version',
            style: textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

// ─── Birthday reminder banner ─────────────────────────────────────────────────

class _ReadOnlyProfileRow extends StatelessWidget {
  const _ReadOnlyProfileRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 88,
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _SettingsSelectionRow extends StatelessWidget {
  const _SettingsSelectionRow({
    required this.title,
    required this.value,
    required this.onTap,
  });

  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SKRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SKSpacing.tapTarget),
          child: Row(
            children: [
              Expanded(child: Text(title)),
              Text(value, style: TextStyle(color: c.textSecondary)),
              const SizedBox(width: SKSpacing.x1),
              Icon(Icons.chevron_right_rounded, color: c.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

class _BirthdayReminderBanner extends StatelessWidget {
  const _BirthdayReminderBanner({required this.child});

  final Child child;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    return Padding(
      padding: const EdgeInsets.only(bottom: SKSpacing.x3),
      child: Container(
        padding: const EdgeInsets.all(SKSpacing.x4),
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(SKRadius.lg),
          border: Border.all(color: c.cta.withValues(alpha: 0.2)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('🎂', style: TextStyle(fontSize: 28)),
            const SizedBox(width: SKSpacing.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.birthdayReminderTitle(child.name),
                    style: textTheme.titleMedium?.copyWith(
                      color: c.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: SKSpacing.x1),
                  Text(
                    l.birthdayFreeEntry,
                    style: textTheme.bodyMedium?.copyWith(
                      color: c.cta,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l.birthdayPackageHint,
                    style: textTheme.bodySmall?.copyWith(
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Children section ─────────────────────────────────────────────────────────

class _ChildrenSection extends StatelessWidget {
  const _ChildrenSection({required this.controller});

  final ChildrenController controller;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    Widget content;
    switch (controller.status) {
      case ChildrenStatus.loading:
        content = const Center(
          child: Padding(
            padding: EdgeInsets.all(SKSpacing.x4),
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      case ChildrenStatus.error:
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              controller.errorMessage ?? l.childrenLoadError,
              style: textTheme.bodyMedium?.copyWith(color: c.danger),
            ),
            const SizedBox(height: SKSpacing.x3),
            SecondaryButton(label: l.retry, onPressed: controller.retry),
          ],
        );
      case ChildrenStatus.empty:
        content = _ChildrenEmptyState(onAdd: () => _showAddChildSheet(context));
      case ChildrenStatus.success:
        content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final child in controller.children) ...[
              _ChildCard(
                child: child,
                onEdit: () => _showEditChildSheet(context, child),
                onDelete: () => _confirmDelete(context, child),
              ),
              const SizedBox(height: SKSpacing.x2),
            ],
          ],
        );
    }

    return _ChildrenSectionFrame(
      title: l.children,
      subtitle: null,
      trailing: controller.status == ChildrenStatus.success
          ? IconButton(
              tooltip: l.add,
              onPressed: () => _showAddChildSheet(context),
              icon: const Icon(Icons.add_rounded),
            )
          : null,
      child: content,
    );
  }

  void _showAddChildSheet(BuildContext context) {
    final l = AppL10n.of(context);
    controller.clearDeleteError();
    unawaited(
      showGlassBottomSheet<void>(
        context: context,
        title: l.addChildSheetTitle,
        initialSize: 0.85,
        maxSize: 0.95,
        builder: (ctx, _) =>
            _ChildFormSheet(controller: controller, childToEdit: null),
      ),
    );
  }

  void _showEditChildSheet(BuildContext context, Child child) {
    final l = AppL10n.of(context);
    controller.clearDeleteError();
    unawaited(
      showGlassBottomSheet<void>(
        context: context,
        title: l.editChild,
        initialSize: 0.85,
        maxSize: 0.95,
        builder: (ctx, _) =>
            _ChildFormSheet(controller: controller, childToEdit: child),
      ),
    );
  }

  void _confirmDelete(BuildContext context, Child child) {
    final l = AppL10n.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.confirmDeleteChild),
        content: Text(child.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.cancel),
          ),
          TextButton(
            onPressed: controller.isSaving
                ? null
                : () async {
                    Navigator.of(ctx).pop();
                    await controller.deleteChild(child.id);
                  },
            child: Text(l.delete),
          ),
        ],
      ),
    );
  }
}

class _ChildrenSectionFrame extends StatelessWidget {
  const _ChildrenSectionFrame({
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return ProfileSectionCard(
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      child: child,
    );
  }
}

class _ChildrenEmptyState extends StatelessWidget {
  const _ChildrenEmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 460;

        return Container(
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(SKRadius.xl),
            border: Border.all(color: c.hairline, width: 0.5),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(SKSpacing.x5),
                child: Flex(
                  direction: isCompact ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: isCompact
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    if (isCompact)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const BBMascot(pose: BBMascotPose.wave, height: 84),
                          const SizedBox(height: SKSpacing.x3),
                          Text(
                            l.addChildSheetTitle,
                            style: SKTextStyles.h2.copyWith(
                              color: SKColors.grape800,
                            ),
                          ),
                          const SizedBox(height: SKSpacing.x1),
                          Text(
                            l.childrenEmptyHint,
                            style: textTheme.bodyMedium?.copyWith(
                              color: c.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      )
                    else
                      Expanded(
                        child: Row(
                          children: [
                            const BBMascot(pose: BBMascotPose.wave, height: 84),
                            const SizedBox(width: SKSpacing.x4),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    l.addChildSheetTitle,
                                    style: SKTextStyles.h2.copyWith(
                                      color: SKColors.grape800,
                                    ),
                                  ),
                                  const SizedBox(height: SKSpacing.x1),
                                  Text(
                                    l.childrenEmptyHint,
                                    style: textTheme.bodyMedium?.copyWith(
                                      color: c.textSecondary,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    SizedBox(
                      width: isCompact ? 0 : SKSpacing.x4,
                      height: isCompact ? SKSpacing.x4 : 0,
                    ),
                    _AddChildButton(onTap: onAdd, expand: isCompact),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AddChildButton extends StatelessWidget {
  const _AddChildButton({required this.onTap, this.expand = false});

  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    final button = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SKRadius.pill),
        child: Ink(
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(SKRadius.pill),
            border: Border.all(
              color: c.cta.withValues(alpha: 0.34),
              width: 1.4,
            ),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: SKSpacing.x4,
            vertical: 14,
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_rounded, size: 20, color: c.cta),
              const SizedBox(width: SKSpacing.x2),
              Text(
                l.add,
                style: textTheme.labelLarge?.copyWith(
                  color: c.cta,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (expand) {
      return SizedBox(width: double.infinity, child: button);
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 138),
      child: button,
    );
  }
}

class _ChildCard extends StatelessWidget {
  const _ChildCard({
    required this.child,
    required this.onEdit,
    required this.onDelete,
  });

  final Child child;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);

    return Container(
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(SKRadius.xl),
        border: Border.all(color: c.hairline),
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(SKSpacing.x3),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final genderLabel = switch (child.gender) {
                  ChildGender.female => l.genderGirl,
                  ChildGender.male => l.genderBoy,
                  ChildGender.unspecified => 'Не указано',
                };

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ChildAvatarBadge(child: child, size: 52),
                        const SizedBox(width: SKSpacing.x3),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  child.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: SKSpacing.x2),
                                _HighlightedDateChip(
                                  label: l.childBirthDate,
                                  value: _formatDate(child.birthDate),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: SKSpacing.x2),
                        _ChildActionMenu(onEdit: onEdit, onDelete: onDelete),
                      ],
                    ),
                    const SizedBox(height: SKSpacing.x3),
                    Wrap(
                      spacing: SKSpacing.x2,
                      runSpacing: SKSpacing.x2,
                      children: [
                        _SoftMetaChip(
                          icon: switch (child.gender) {
                            ChildGender.female => Icons.girl_rounded,
                            ChildGender.male => Icons.boy_rounded,
                            ChildGender.unspecified => Icons.person_outline,
                          },
                          label: genderLabel,
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

enum _ChildCardMenuAction { edit, delete }

class _ChildAvatarBadge extends StatelessWidget {
  const _ChildAvatarBadge({required this.child, required this.size});

  final Child child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final name = child.name.trim();
    // Initial letter only: no gender-based pictograms for a child's avatar.
    final initial = name.isEmpty ? '' : name.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.accentSoft,
        border: Border.all(color: c.accent, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: SKTextStyles.h1.copyWith(fontSize: size * 0.42, color: c.accent),
      ),
    );
  }
}

class _HighlightedDateChip extends StatelessWidget {
  const _HighlightedDateChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SKSpacing.x3,
        vertical: SKSpacing.x2,
      ),
      decoration: BoxDecoration(
        color: c.cta.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(SKRadius.pill),
        border: Border.all(color: c.cta.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.cake_rounded, size: 16, color: c.cta),
          const SizedBox(width: SKSpacing.x2),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: textTheme.labelSmall?.copyWith(
                  color: c.cta,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                value,
                style: textTheme.bodyMedium?.copyWith(
                  color: c.cta,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SoftMetaChip extends StatelessWidget {
  const _SoftMetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SKSpacing.x3,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(SKRadius.pill),
        border: Border.all(color: c.hairline, width: 0.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: c.textSecondary),
          const SizedBox(width: SKSpacing.x1),
          Text(
            label,
            style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _ChildActionMenu extends StatelessWidget {
  const _ChildActionMenu({required this.onEdit, required this.onDelete});

  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;

    return Container(
      decoration: BoxDecoration(
        color: c.elevated,
        shape: BoxShape.circle,
        border: Border.all(color: c.hairline, width: 0.5),
      ),
      child: PopupMenuButton<_ChildCardMenuAction>(
        tooltip: '',
        padding: const EdgeInsets.all(10),
        icon: Icon(Icons.more_horiz_rounded, color: c.textPrimary),
        onSelected: (value) {
          switch (value) {
            case _ChildCardMenuAction.edit:
              onEdit();
              break;
            case _ChildCardMenuAction.delete:
              onDelete();
              break;
          }
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: _ChildCardMenuAction.edit,
            child: Row(
              children: [
                const Icon(Icons.edit_outlined, size: 18),
                const SizedBox(width: SKSpacing.x2),
                Text(l.edit),
              ],
            ),
          ),
          PopupMenuItem(
            value: _ChildCardMenuAction.delete,
            child: Builder(
              builder: (context) {
                final c = SKTheme.of(context).colors;
                return Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: c.danger,
                    ),
                    const SizedBox(width: SKSpacing.x2),
                    Text(l.delete, style: TextStyle(color: c.danger)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Child form sheet ─────────────────────────────────────────────────────────

class _ChildFormSheet extends StatefulWidget {
  const _ChildFormSheet({required this.controller, required this.childToEdit});

  final ChildrenController controller;
  final Child? childToEdit;

  @override
  State<_ChildFormSheet> createState() => _ChildFormSheetState();
}

class _ChildFormSheetState extends State<_ChildFormSheet> {
  late final TextEditingController _nameController;
  DateTime? _birthDate;
  ChildGender? _gender;

  String? _nameError;
  String? _birthDateError;
  String? _genderError;
  bool _guardianConsent = false;
  String? _guardianError;

  @override
  void initState() {
    super.initState();
    final child = widget.childToEdit;
    _nameController = TextEditingController(text: child?.name ?? '');
    _birthDate = child?.birthDate;
    _gender = child?.gender ?? ChildGender.unspecified;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  bool _validate(AppL10n l) {
    bool ok = true;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _nameError = l.childNameRequired;
      ok = false;
    } else if (name.length > 100) {
      _nameError = l.childNameTooLong;
      ok = false;
    } else {
      _nameError = null;
    }

    if (_birthDate == null) {
      _birthDateError = l.childBirthDateRequired;
      ok = false;
    } else {
      final now = DateTime.now();
      if (_birthDate!.isAfter(now)) {
        _birthDateError = l.childBirthDateFuture;
        ok = false;
      } else {
        _birthDateError = null;
      }
    }

    // Gender is optional; unspecified is a valid persisted value.
    _genderError = null;

    setState(() {});
    return ok;
  }

  Future<void> _submit(AppL10n l) async {
    if (!_validate(l)) return;
    if (widget.childToEdit == null && !_guardianConsent) {
      setState(() => _guardianError = l.t(
            'Подтвердите согласие, чтобы добавить ребёнка.',
            'Баланы қосу үшін келісімді растаңыз.',
          ));
      return;
    }

    bool success;
    if (widget.childToEdit != null) {
      success = await widget.controller.editChild(
        childId: widget.childToEdit!.id,
        name: _nameController.text.trim(),
        birthDate: _birthDate!,
        gender: _gender!,
      );
    } else {
      success = await widget.controller.addChild(
        name: _nameController.text.trim(),
        birthDate: _birthDate!,
        gender: _gender!,
        childConsentVersion: AppEnvironment.childConsentVersion,
      );
    }

    if (success && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _pickDate(BuildContext context, AppL10n l) async {
    final now = DateTime.now();
    final initial = _birthDate ?? DateTime(now.year - 3);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateUtils.dateOnly(now),
      helpText: l.datePickerHelpText,
      cancelText: l.datePickerCancel,
      confirmText: l.datePickerConfirm,
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _birthDate = picked;
        _birthDateError = null;
      });
      widget.controller.clearFormError();
    }
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final l = AppL10n.of(context);
        final theme = Theme.of(context);
        final textTheme = theme.textTheme;
        final c = SKTheme.of(context).colors;
        final isEditing = widget.childToEdit != null;

        final localTheme = theme.copyWith(
          inputDecorationTheme: theme.inputDecorationTheme.copyWith(
            fillColor: c.elevated,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: SKSpacing.x4,
              vertical: 18,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(SKRadius.lg),
              borderSide: BorderSide(color: c.hairline),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(SKRadius.lg),
              borderSide: BorderSide(color: c.hairline),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(SKRadius.lg),
              borderSide: BorderSide(color: c.cta, width: 1.8),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(SKRadius.lg),
              borderSide: BorderSide(color: c.danger, width: 1.8),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(SKRadius.lg),
              borderSide: BorderSide(color: c.danger, width: 1.8),
            ),
          ),
        );

        return Theme(
          data: localTheme,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              SKSpacing.x4,
              SKSpacing.x4,
              SKSpacing.x4,
              SKSpacing.x4 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ChildFormAvatar(gender: _gender),
                    const SizedBox(width: SKSpacing.x4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isEditing ? l.editChild : l.addChildSheetTitle,
                            style: textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: SKSpacing.x1),
                          Text(
                            l.childFormHint,
                            style: textTheme.bodyMedium?.copyWith(
                              color: c.textSecondary,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: SKSpacing.x5),
                StarKidsInputField(
                  controller: _nameController,
                  label: l.childName,
                  errorText: _nameError,
                  onChanged: (_) {
                    if (_nameError != null) {
                      setState(() => _nameError = null);
                    }
                    widget.controller.clearFormError();
                  },
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: SKSpacing.x3),
                _DatePickerField(
                  label: l.childBirthDate,
                  selectedDate: _birthDate,
                  errorText: _birthDateError,
                  dateLabel: _birthDate != null
                      ? _formatDate(_birthDate!)
                      : l.dateNotSet,
                  onTap: () => _pickDate(context, l),
                ),
                const SizedBox(height: SKSpacing.x3),
                _GenderSelector(
                  selected: _gender,
                  errorText: _genderError,
                  onSelected: (g) => setState(() {
                    _gender = g;
                    _genderError = null;
                    widget.controller.clearFormError();
                  }),
                ),
                if (!isEditing) ...[
                  const SizedBox(height: SKSpacing.x3),
                  GuardianConsentCheckbox(
                    value: _guardianConsent,
                    errorText: _guardianError,
                    onChanged: (v) => setState(() {
                      _guardianConsent = v;
                      _guardianError = null;
                    }),
                  ),
                ],
                if (widget.controller.formError != null) ...[
                  const SizedBox(height: SKSpacing.x3),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(SKSpacing.x3),
                    decoration: BoxDecoration(
                      color: c.dangerSoft,
                      borderRadius: BorderRadius.circular(SKRadius.lg),
                      border: Border.all(
                        color: c.danger.withValues(alpha: 0.22),
                      ),
                    ),
                    child: Text(
                      widget.controller.formError!,
                      style: textTheme.bodySmall?.copyWith(
                        color: c.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: SKSpacing.x5),
                PrimaryButton(
                  label: isEditing ? l.save : l.add,
                  onPressed:
                      widget.controller.isSaving ? null : () => _submit(l),
                ),
                const SizedBox(height: SKSpacing.x2),
                SecondaryButton(
                  label: l.cancel,
                  fullWidth: true,
                  onPressed: widget.controller.isSaving
                      ? null
                      : () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ChildFormAvatar extends StatelessWidget {
  const _ChildFormAvatar({required this.gender});

  final ChildGender? gender;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final emoji = gender == ChildGender.female
        ? '👧'
        : gender == ChildGender.male
            ? '👦'
            : '🧸';
    final colors = gender == ChildGender.female
        ? const [Color(0xFFD8C7FF), Color(0xFFECE3FF)]
        : const [Color(0xFFD8C7FF), Color(0xFFF5F0FF)];

    return Container(
      width: 64,
      height: 64,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gender == null ? [c.accentSoft, c.elevated] : colors,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(shape: BoxShape.circle, color: c.elevated),
        child: Center(child: Text(emoji, style: const TextStyle(fontSize: 26))),
      ),
    );
  }
}

class _DatePickerField extends StatelessWidget {
  const _DatePickerField({
    required this.label,
    required this.selectedDate,
    required this.errorText,
    required this.dateLabel,
    required this.onTap,
  });

  final String label;
  final DateTime? selectedDate;
  final String? errorText;
  final String dateLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;
    final borderColor = errorText != null ? c.danger : c.hairline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(SKRadius.lg),
            child: Ink(
              decoration: BoxDecoration(
                color: c.elevated,
                border: Border.all(color: borderColor),
                borderRadius: BorderRadius.circular(SKRadius.lg),
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: SKSpacing.x4,
                vertical: SKSpacing.x3,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: textTheme.bodySmall?.copyWith(
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          dateLabel,
                          style: textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color:
                                selectedDate == null ? c.textSecondary : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: SKSpacing.x3),
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.bg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.calendar_today_rounded,
                      size: 18,
                      color: c.cta,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: SKSpacing.x2),
            child: Text(
              errorText!,
              style: textTheme.bodySmall?.copyWith(color: c.danger),
            ),
          ),
        ],
      ],
    );
  }
}

class _GenderSelector extends StatelessWidget {
  const _GenderSelector({
    required this.selected,
    required this.errorText,
    required this.onSelected,
  });

  final ChildGender? selected;
  final String? errorText;
  final ValueChanged<ChildGender> onSelected;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.childGender,
          style: textTheme.bodySmall?.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: SKSpacing.x2),
        LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 360;

            if (isCompact) {
              return Column(
                children: [
                  _GenderOption(
                    label: l.genderBoy,
                    emoji: '👦',
                    isSelected: selected == ChildGender.male,
                    onTap: () => onSelected(ChildGender.male),
                  ),
                  const SizedBox(height: SKSpacing.x2),
                  _GenderOption(
                    label: l.genderGirl,
                    emoji: '👧',
                    isSelected: selected == ChildGender.female,
                    onTap: () => onSelected(ChildGender.female),
                  ),
                ],
              );
            }

            return Row(
              children: [
                Expanded(
                  child: _GenderOption(
                    label: l.genderBoy,
                    emoji: '👦',
                    isSelected: selected == ChildGender.male,
                    onTap: () => onSelected(ChildGender.male),
                  ),
                ),
                const SizedBox(width: SKSpacing.x2),
                Expanded(
                  child: _GenderOption(
                    label: l.genderGirl,
                    emoji: '👧',
                    isSelected: selected == ChildGender.female,
                    onTap: () => onSelected(ChildGender.female),
                  ),
                ),
              ],
            );
          },
        ),
        if (errorText != null) ...[
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: SKSpacing.x2),
            child: Text(
              errorText!,
              style: textTheme.bodySmall?.copyWith(color: c.danger),
            ),
          ),
        ],
      ],
    );
  }
}

class _GenderOption extends StatelessWidget {
  const _GenderOption({
    required this.label,
    required this.emoji,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final String emoji;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(SKRadius.lg),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(SKSpacing.x3),
          decoration: BoxDecoration(
            color: isSelected ? c.cta.withValues(alpha: 0.08) : c.elevated,
            borderRadius: BorderRadius.circular(SKRadius.lg),
            border: Border.all(
              color: isSelected ? c.cta : c.hairline,
              width: isSelected ? 1.8 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isSelected ? c.cta.withValues(alpha: 0.12) : c.bg,
                ),
                child: Center(
                  child: Text(emoji, style: const TextStyle(fontSize: 20)),
                ),
              ),
              const SizedBox(width: SKSpacing.x3),
              Expanded(
                child: Text(
                  label,
                  style: textTheme.bodyMedium?.copyWith(
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    color: isSelected ? c.cta : null,
                  ),
                ),
              ),
              if (isSelected)
                Icon(Icons.check_circle_rounded, size: 18, color: c.cta),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Header card ─────────────────────────────────────────────────────────────

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({
    required this.profile,
    required this.isUploadingAvatar,
    required this.onPickAvatar,
    required this.onDeleteAvatar,
  });

  final UserProfile? profile;
  final bool isUploadingAvatar;
  final Future<void> Function() onPickAvatar;
  final Future<void> Function()? onDeleteAvatar;

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final c = SKTheme.of(context).colors;
    final l = AppL10n.of(context);
    // Only real account data: no invented name or e-mail when the profile is empty.
    final fullName = p?.fullName.trim() ?? '';
    final name = fullName.isNotEmpty ? fullName : l.profileDefault;
    final contact = (p?.email?.isNotEmpty == true)
        ? p!.email!
        : ((p?.phone?.isNotEmpty == true) ? p!.phone! : null);

    return ClipRRect(
      borderRadius: BorderRadius.circular(SKRadius.xl),
      child: ColoredBox(
        color: c.slab,
        child: Stack(
          children: [
            Positioned(
              left: -4,
              top: -10,
              child: ExcludeSemantics(
                child: Transform.rotate(
                  angle: -0.105,
                  child: Text(
                    'BOOM',
                    style: SKTextStyles.d1.copyWith(
                      fontSize: 120,
                      height: 1,
                      letterSpacing: -4,
                      color: c.slabDeep,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SKSpacing.x5,
                SKSpacing.x6,
                SKSpacing.x5,
                SKSpacing.x6,
              ),
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  children: [
                    _AvatarSection(
                      profile: p,
                      isUploading: isUploadingAvatar,
                      onPickAvatar: onPickAvatar,
                      onDeleteAvatar: onDeleteAvatar,
                    ),
                    const SizedBox(height: SK.s4),
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: SKTextStyles.d3.copyWith(color: c.onSlab),
                    ),
                    if (contact != null) ...[
                      const SizedBox(height: SK.s1),
                      Text(
                        contact,
                        textAlign: TextAlign.center,
                        style: SKTextStyles.body.copyWith(color: c.onSlabMuted),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvatarSection extends StatelessWidget {
  const _AvatarSection({
    required this.profile,
    required this.isUploading,
    required this.onPickAvatar,
    required this.onDeleteAvatar,
  });

  final UserProfile? profile;
  final bool isUploading;
  final Future<void> Function() onPickAvatar;
  final Future<void> Function()? onDeleteAvatar;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    if (!AppEnvironment.avatarUploadEnabled) {
      return _AvatarCircle(profile: profile, isUploading: false);
    }
    return GestureDetector(
      onTap: isUploading ? null : onPickAvatar,
      child: Stack(
        children: [
          _AvatarCircle(profile: profile, isUploading: isUploading),
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: c.elevated,
                shape: BoxShape.circle,
                border: Border.all(color: c.hairline),
              ),
              child: Icon(
                Icons.camera_alt_rounded,
                color: c.textPrimary,
                size: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AvatarCircle extends StatelessWidget {
  const _AvatarCircle({required this.profile, required this.isUploading});

  final UserProfile? profile;
  final bool isUploading;

  @override
  Widget build(BuildContext context) {
    const size = 84.0;
    final c = SKTheme.of(context).colors;
    final avatarUrl = profile?.avatarUrl;

    Widget inner;
    if (isUploading) {
      inner = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c.elevated, shape: BoxShape.circle),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    } else if (avatarUrl != null && avatarUrl.isNotEmpty) {
      inner = ClipOval(
        child: CachedNetworkImage(
          imageUrl: avatarUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          placeholder: (_, __) =>
              _AvatarFallback(initials: profile?.initials ?? 'SK', size: size),
          errorWidget: (_, __, ___) =>
              _AvatarFallback(initials: profile?.initials ?? 'SK', size: size),
        ),
      );
    } else {
      inner = _AvatarFallback(initials: profile?.initials ?? 'SK', size: size);
    }

    return SizedBox(width: size, height: size, child: inner);
  }
}

class _AvatarFallback extends StatelessWidget {
  const _AvatarFallback({required this.initials, required this.size});

  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7A3FE0), Color(0xFF4D1BA3)],
        ),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Text(
          initials,
          style: TextStyle(
            fontFamily: SKTypography.display,
            fontSize: 32,
            color: Colors.white,
            fontWeight: FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

// ─── Inline error banner ─────────────────────────────────────────────────────

class _InlineErrorBanner extends StatelessWidget {
  const _InlineErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SKSpacing.x4,
        vertical: SKSpacing.x3,
      ),
      decoration: BoxDecoration(
        color: c.dangerSoft,
        borderRadius: BorderRadius.circular(SKRadius.md),
        border: Border.all(color: c.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: c.danger, size: 20),
          const SizedBox(width: SKSpacing.x2),
          Expanded(
            child: Text(message, style: Theme.of(context).textTheme.bodySmall),
          ),
          const SizedBox(width: SKSpacing.x1),
          GestureDetector(
            onTap: onDismiss,
            child: Icon(Icons.close_rounded, color: c.textSecondary, size: 18),
          ),
        ],
      ),
    );
  }
}

// ─── Request preview item ─────────────────────────────────────────────────────

class _RequestPreviewItem extends StatelessWidget {
  const _RequestPreviewItem({required this.item});

  final RequestHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final c = SKTheme.of(context).colors;

    return Container(
      padding: const EdgeInsets.all(SKSpacing.x3),
      decoration: BoxDecoration(
        color: c.bg,
        borderRadius: BorderRadius.circular(SKRadius.sm),
        border: Border.all(color: c.hairline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.type.label, style: textTheme.labelMedium),
                if (item.branch != null) ...[
                  const SizedBox(height: 2),
                  Text(item.branch!.name, style: textTheme.bodySmall),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: SKSpacing.x2,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(SKRadius.pill),
            ),
            child: Text(
              item.status.label,
              style: textTheme.labelSmall?.copyWith(color: c.cta),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Settings section widgets ─────────────────────────────────────────────────

class _NotificationToggleRow extends StatelessWidget {
  const _NotificationToggleRow({required this.notificationsController});

  final MobileNotificationsController notificationsController;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final l = AppL10n.of(context);
    final status = notificationsController.status;
    final isGranted = status == NotificationPermissionStatus.granted;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.pushNotifications, style: textTheme.bodyLarge),
              Text(_labelForStatus(status, l), style: textTheme.bodySmall),
            ],
          ),
        ),
        Switch(
          value: isGranted,
          // Thumb must contrast with the track: both were `cta`, which made
          // the on state an unreadable solid pill.
          activeTrackColor: SKTheme.of(context).colors.cta,
          activeThumbColor: Colors.white,
          onChanged: notificationsController.isBusy
              ? null
              : (value) {
                  if (value) {
                    notificationsController.requestPermission();
                  } else {
                    notificationsController.openSystemSettings();
                  }
                },
        ),
      ],
    );
  }

  String _labelForStatus(NotificationPermissionStatus status, AppL10n l) {
    return switch (status) {
      NotificationPermissionStatus.unknown => l.notifUnknown,
      NotificationPermissionStatus.granted => l.notifEnabled,
      NotificationPermissionStatus.denied => l.notifDisabled,
      NotificationPermissionStatus.unavailable => l.notifUnavailable,
    };
  }
}

// ─── Stat row ─────────────────────────────────────────────────────────────────

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.controller,
    required this.childrenController,
    required this.loyaltyController,
  });

  final ProfileController controller;
  final ChildrenController childrenController;
  final LoyaltyController loyaltyController;

  @override
  Widget build(BuildContext context) {
    final cells = <Widget>[
      if (AppEnvironment.requestFormsEnabled)
        _StatCell(
          value: controller.previewRequests.length.toString(),
          label: 'Заявки',
        ),
      if (AppEnvironment.familyEnabled)
        _StatCell(
          value: childrenController.children.length.toString(),
          label: 'Дети',
        ),
      if (AppEnvironment.loyaltyVisible)
        _StatCell(
          value: loyaltyController.status == LoyaltyViewStatus.success
              ? _formatBonusBalance(
                  loyaltyController.account?.availableBalance ?? 0,
                )
              : loyaltyController.status == LoyaltyViewStatus.loading
                  ? '…'
                  : '0',
          label: 'Бонусы',
        ),
    ];
    if (cells.isEmpty) return const SizedBox.shrink();
    return SolidCard(
      padding: const EdgeInsets.all(SKSpacing.x4),
      radius: SKRadius.xl,
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const _StatDivider(),
            cells[i],
          ],
        ],
      ),
    );
  }
}

String _formatBonusBalance(int value) {
  final raw = value.toString();
  final buffer = StringBuffer();
  for (var index = 0; index < raw.length; index++) {
    if (index > 0 && (raw.length - index) % 3 == 0) buffer.write(' ');
    buffer.write(raw[index]);
  }
  return buffer.toString();
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: SKTextStyles.price.copyWith(
              fontSize: 26,
              color: SKColors.grape800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: SKTextStyles.nav.copyWith(
              fontSize: 13,
              color: c.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  const _StatDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 32,
      color: SKTheme.of(context).colors.hairline,
    );
  }
}
