import '../../../../core/figma/figma_entries.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../app/config/app_environment.dart';
import '../../../../app/di/service_registry.dart';
import '../../../../app/router/app_routes.dart';
import '../../../../app/widgets/figma_root_navigation.dart';
import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../../core/settings/app_settings_controller.dart';
import '../../../account_deletion/presentation/account_deletion_page.dart';
import '../../../auth/presentation/widgets/phone_otp_panel.dart';
import '../../../children/presentation/controllers/children_controller.dart';
import '../../../notifications/domain/notification_permission_status.dart';
import '../../../notifications/presentation/controllers/mobile_notifications_controller.dart';
import '../../../security/presentation/widgets/security_center_entry.dart';
import '../avatar_pick_flow.dart';
import '../controllers/profile_controller.dart';
import 'figma_family.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    this.controller,
    this.notificationsController,
    this.childrenControllerOverride,
    this.settingsControllerOverride,
    this.onOpenBranchSelection,
    this.onOpenAllRequests,
    this.onLogout,
    this.onPickAvatar,
    this.onDeleteAccount,
    this.onOpenSecurity,
    this.onLinkPhone,
    this.appVersionOverride,
  });

  final ProfileController? controller;
  final MobileNotificationsController? notificationsController;
  final ChildrenController? childrenControllerOverride;
  final AppSettingsController? settingsControllerOverride;
  final VoidCallback? onOpenBranchSelection;
  final VoidCallback? onOpenAllRequests;
  final Future<void> Function()? onLogout;
  final Future<void> Function()? onPickAvatar;
  final VoidCallback? onDeleteAccount;
  final VoidCallback? onOpenSecurity;
  final VoidCallback? onLinkPhone;
  final String? appVersionOverride;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late final ProfileController _controller;
  late final MobileNotificationsController _notificationsController;
  late final ChildrenController _childrenController;
  late final AppSettingsController _settingsController;

  final _firstNameTextController = TextEditingController();
  final _lastNameTextController = TextEditingController();
  final _emailTextController = TextEditingController();

  bool _didInitTextControllers = false;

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

    unawaited(_controller.load());
    unawaited(_notificationsController.bootstrap());
    unawaited(_childrenController.load());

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

  Future<void> _handleLogout() async {
    final confirmed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (page) {
          final l = AppL10n.of(page);
          return FigmaScreen(
            title: l.t('Выйти из аккаунта', 'Аккаунттан шығу'),
            onBack: () => Navigator.of(page).pop(false),
            body: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
              child: Column(
                children: [
                  Image.asset('assets/images/figma_logout.png',
                      height: 230, excludeFromSemantics: true),
                  const SizedBox(height: 28),
                  Text(l.t('До скорой встречи!', 'Көріскенше!'),
                      textAlign: TextAlign.center,
                      style: figmaText(28, 34,
                          figmaIsDark(page) ? figmaDarkHeading : figmaPurple)),
                  const SizedBox(height: 27),
                  Text(
                      l.t('Вы сможете снова войти в свой аккаунт.',
                          'Аккаунтыңызға қайта кіре аласыз.'),
                      textAlign: TextAlign.center,
                      style: figmaText(16, 22, figmaColor(context, figmaMuted),
                          weight: 400)),
                ],
              ),
            ),
            footer: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FigmaFooter(
                    floating: true,
                    bottomPadding: 0,
                    label: l.logout,
                    purple: true,
                    onPressed: () => Navigator.of(page).pop(true)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x14481b94),
                            offset: Offset(0, 6),
                            blurRadius: 16,
                            spreadRadius: -2),
                      ],
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(page).pop(false),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: figmaSurface(page),
                          side: const BorderSide(
                              color: Color(0xffd9ccf5), width: 1.5),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18)),
                        ),
                        child: Text(l.t('Остаться', 'Қалу'),
                            style:
                                figmaText(18, 24, figmaColor(page, figmaInk))),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                    height: MediaQuery.paddingOf(page).bottom > 36
                        ? MediaQuery.paddingOf(page).bottom + 12
                        : 48),
              ],
            ),
          );
        },
      ),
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
    if (widget.onPickAvatar != null) {
      await widget.onPickAvatar!();
      return;
    }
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

  void _open(Widget page) {
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
  }

  Widget _profileValue({required String label, required String value}) => Text(
      '$label · $value',
      style: figmaText(16, 22, figmaColor(context, figmaMuted), weight: 400));

  Future<void> _saveProfile(BuildContext page) async {
    await _controller.saveChanges();
    if (page.mounted && _controller.errorMessage == null) {
      Navigator.of(page).pop();
    }
  }

  void _editProfile() {
    final profile = _controller.profile;
    _firstNameTextController.text = profile?.firstName ?? '';
    _lastNameTextController.text = profile?.lastName ?? '';
    _emailTextController.text = profile?.email ?? '';
    _controller.updateFirstName(_firstNameTextController.text);
    _controller.updateLastName(_lastNameTextController.text);
    _open(AnimatedBuilder(
      animation: _controller,
      builder: (page, _) {
        final l = AppL10n.of(page);
        final keyboard = MediaQuery.viewInsetsOf(page).bottom;
        return FigmaScreen(
          title: l.t('Мои данные', 'Менің деректерім'),
          onBack: () => Navigator.of(page).pop(),
          footer: keyboard == 0
              ? FigmaFooter(
                  floating: true,
                  label: l.save,
                  purple: true,
                  onPressed:
                      _controller.canSave ? () => _saveProfile(page) : null)
              : null,
          body: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            children: [
              Image.asset('assets/images/figma_profile_edit.png',
                  height: 120, excludeFromSemantics: true),
              const SizedBox(height: 16),
              Text(l.firstName,
                  style: figmaText(14, 20, figmaColor(context, figmaInk),
                      weight: 500)),
              TextField(
                controller: _firstNameTextController,
                style: figmaText(16, 22, figmaColor(context, figmaInk),
                    weight: 400),
                decoration: figmaFieldDecoration(page,
                    hint: l.firstName,
                    highlighted: true,
                    error: _controller.firstNameError),
                onChanged: _controller.updateFirstName,
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 16),
              Text(l.lastName,
                  style: figmaText(14, 20, figmaColor(context, figmaInk),
                      weight: 500)),
              TextField(
                controller: _lastNameTextController,
                style: figmaText(16, 22, figmaColor(context, figmaInk),
                    weight: 400),
                decoration: figmaFieldDecoration(page,
                    hint: l.lastName, error: _controller.lastNameError),
                onChanged: _controller.updateLastName,
                textCapitalization: TextCapitalization.words,
              ),
              const SizedBox(height: 16),
              Text(l.t('Номер телефона', 'Телефон нөмірі'),
                  style: figmaText(14, 20, figmaColor(context, figmaInk),
                      weight: 500)),
              InputDecorator(
                decoration: figmaFieldDecoration(page, hint: '—'),
                child: Text(
                    profile?.phone?.isNotEmpty == true ? profile!.phone! : '—',
                    style: figmaText(16, 22, figmaColor(context, figmaInk),
                        weight: 400)),
              ),
              const SizedBox(height: 16),
              Text(l.email,
                  style: figmaText(14, 20, figmaColor(context, figmaInk),
                      weight: 500)),
              TextField(
                readOnly: true,
                controller: _emailTextController,
                style: figmaText(16, 22, figmaColor(context, figmaInk),
                    weight: 400),
                decoration: figmaFieldDecoration(page,
                    hint: l.t('Необязательно', 'Міндетті емес')),
              ),
              if (AppEnvironment.whatsappOtpEnabled) _buildWhatsappRow(page, l),
              TextButton(
                  onPressed: _controller.isUploadingAvatar
                      ? null
                      : _pickAndUploadAvatar,
                  child: Text(l.t('Изменить фото', 'Фотоны өзгерту'),
                      style: figmaText(16, 22,
                          figmaIsDark(page) ? figmaDarkHeading : figmaPurple))),
              if (_controller.profile?.hasAvatar ?? false)
                TextButton(
                    onPressed: _handleDeleteAvatar,
                    child: Text(l.t('Удалить фото', 'Фотоны жою'),
                        style: figmaText(16, 22, const Color(0xffbd2860)))),
              if (_controller.errorMessage != null)
                Text(_controller.errorMessage!,
                    style: const TextStyle(color: Colors.red)),
              if (keyboard != 0)
                TextButton(
                    onPressed:
                        _controller.canSave ? () => _saveProfile(page) : null,
                    child: Text(l.save,
                        style: figmaText(
                            16,
                            22,
                            figmaIsDark(page)
                                ? figmaDarkHeading
                                : figmaPurple))),
            ],
          ),
        );
      },
    ));
  }

  void _openSettings() {
    _open(AnimatedBuilder(
      animation:
          Listenable.merge([_settingsController, _notificationsController]),
      builder: (page, _) {
        final l = AppL10n.of(page);
        final granted = _notificationsController.status ==
            NotificationPermissionStatus.granted;
        return FigmaScreen(
          title: l.settings,
          onBack: () => Navigator.of(page).pop(),
          footer: FigmaFooter(
              floating: true,
              label: l.t('Готово', 'Дайын'),
              purple: true,
              onPressed: () => Navigator.of(page).pop()),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
            children: [
              FigmaRow(
                  title: l.language,
                  subtitle:
                      _settingsController.locale == 'ru' ? l.langRu : l.langKk,
                  onTap: FigmaEntries.maybeOf(page)?.onLanguageTheme ??
                      () => _showLanguagePicker(page)),
              FigmaRow(
                  title: l.theme,
                  subtitle:
                      _settingsController.isDark ? l.themeDark : l.themeLight,
                  onTap: FigmaEntries.maybeOf(page)?.onLanguageTheme ??
                      () => _showThemePicker(page)),
              if (AppEnvironment.firebaseEnabled)
                FigmaRow(
                    title: l.pushNotifications,
                    subtitle: l.t(
                        'Новости и предложения', 'Жаңалықтар мен ұсыныстар'),
                    trailing: Switch(
                        value: granted,
                        onChanged: _notificationsController.isBusy
                            ? null
                            : (value) {
                                if (value) {
                                  _notificationsController.requestPermission();
                                } else {
                                  _notificationsController.openSystemSettings();
                                }
                              })),
              if (SecurityCenterEntry.available)
                FigmaRow(
                    title: l.t('Безопасность аккаунта', 'Аккаунт қауіпсіздігі'),
                    onTap: widget.onOpenSecurity ??
                        () => SecurityCenterEntry.open(page)),
              FigmaRow(
                  title: l.t('Поддержка', 'Қолдау'),
                  subtitle: l.t('Контакты парка', 'Парк байланыстары'),
                  onTap: () =>
                      Navigator.of(page).pushNamed(AppRoutes.contacts)),
              FigmaRow(
                  title: l.t('Мой филиал', 'Менің филиалым'),
                  onTap: _handleOpenBranchSelection),
              FigmaRow(
                  title: l.t('Мои заявки', 'Менің өтінімдерім'),
                  onTap: FigmaEntries.maybeOf(page)?.onRequests ??
                      _handleOpenAllRequests),
              if (FigmaEntries.maybeOf(page)?.onDocuments != null)
                FigmaRow(
                    title: l.t('Документы', 'Құжаттар'),
                    subtitle: l.t('Политика конфиденциальности и правила',
                        'Құпиялылық саясаты және ережелер'),
                    onTap: FigmaEntries.maybeOf(page)!.onDocuments),
              TextButton(
                key: const ValueKey('profile-delete-account'),
                style: TextButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: widget.onDeleteAccount ??
                    () => Navigator.of(page).push<void>(MaterialPageRoute(
                        builder: (_) => const AccountDeletionPage())),
                child: Text(l.t('Удалить аккаунт', 'Аккаунтты жою'),
                    style: figmaText(16, 21, const Color(0xffc0392b),
                        nunito: true)),
              ),
              if (widget.appVersionOverride?.isNotEmpty ?? false)
                Text('${l.version} ${widget.appVersionOverride}',
                    style: figmaText(14, 20, figmaColor(context, figmaMuted))),
            ],
          ),
        );
      },
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return FigmaScreen(
      titleTop: 57,
      title: l.profileTitle,
      footer: const FigmaRootNavigation(current: 'user'),
      body: AnimatedBuilder(
        animation: Listenable.merge([_controller, _childrenController]),
        builder: (context, _) {
          if (_controller.status == ProfileViewStatus.loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (_controller.status == ProfileViewStatus.error) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l.profileLoadError,
                      style: figmaText(20, 26, figmaColor(context, figmaInk))),
                  if (_controller.errorMessage != null)
                    Text(_controller.errorMessage!),
                  TextButton(
                      onPressed: _controller.retry, child: Text(l.retry)),
                ],
              ),
            );
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(
                24, 0, 24, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              Transform.translate(
                offset: const Offset(0, -14),
                child: Material(
                  color: figmaSurface(context),
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    onTap: _editProfile,
                    borderRadius: BorderRadius.circular(24),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 24, 14, 12),
                      child: Row(
                        children: [
                          Expanded(
                              child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l.t('Мой аккаунт', 'Менің аккаунтым'),
                                  style: figmaText(
                                      23, 27, figmaColor(context, figmaInk))),
                              const SizedBox(height: 6),
                              Text(l.t('Данные профиля', 'Профиль деректері'),
                                  style: figmaText(
                                      14, 20, figmaColor(context, figmaMuted),
                                      weight: 400)),
                              const SizedBox(height: 13),
                              Text(l.t('Редактировать', 'Өңдеу'),
                                  style: figmaText(
                                      14,
                                      20,
                                      figmaIsDark(context)
                                          ? figmaDarkHeading
                                          : figmaPurple,
                                      weight: 500)),
                            ],
                          )),
                          Image.asset('assets/images/figma_promo_heart.png',
                              width: 112,
                              height: 96,
                              excludeFromSemantics: true),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 15),
              FigmaRow(
                  title: l.t('Моя семья', 'Менің отбасым'),
                  subtitle: l.t('Детские профили', 'Бала профильдері'),
                  image: 'assets/images/figma_promo_heart.png',
                  onTap: () =>
                      _open(FigmaFamilyPage(controller: _childrenController))),
              FigmaRow(
                title: l.t('Бонусы', 'Бонустар'),
                subtitle:
                    l.t('Баланс пока недоступен', 'Баланс әзірге қолжетімсіз'),
                image: 'assets/images/figma_profile_loyalty.png',
              ),
              FigmaRow(
                  title: l.settings,
                  subtitle:
                      l.t('Язык и уведомления', 'Тіл және хабарландырулар'),
                  onTap: _openSettings),
              FigmaRow(
                  title: l.t('Поддержка', 'Қолдау'),
                  subtitle: l.t('Связаться с парком', 'Паркпен байланысу'),
                  image: 'assets/images/figma_profile_support.png',
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.contacts)),
              if (FigmaEntries.maybeOf(context)?.onRequests != null)
                FigmaRow(
                    title: l.t('Мои заявки', 'Менің өтінімдерім'),
                    subtitle: l.t(
                        'Статус заявок на праздник', 'Мерекеге өтінімдер күйі'),
                    onTap: FigmaEntries.maybeOf(context)!.onRequests),
              FigmaRow(
                  title: l.t('Выйти из аккаунта', 'Аккаунттан шығу'),
                  onTap: _handleLogout),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showLanguagePicker(BuildContext context) async {
    final l = AppL10n.of(context);
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor:
          figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.language,
                  style: figmaText(22, 28, figmaColor(context, figmaInk))),
              const SizedBox(height: 16),
              for (final option in [('ru', l.langRu), ('kk', l.langKk)])
                FigmaRow(
                  title: option.$2,
                  trailing: _settingsController.locale == option.$1
                      ? Icon(Icons.check_rounded,
                          color: figmaIsDark(context)
                              ? figmaDarkHeading
                              : figmaPurple)
                      : const SizedBox(width: 32),
                  onTap: () => Navigator.of(sheetContext).pop(option.$1),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected != null) await _settingsController.setLocale(selected);
  }

  Future<void> _showThemePicker(BuildContext context) async {
    final l = AppL10n.of(context);
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      backgroundColor:
          figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.theme,
                  style: figmaText(22, 28, figmaColor(context, figmaInk))),
              const SizedBox(height: 16),
              for (final option in [
                (ThemeMode.light, l.themeLight),
                (ThemeMode.dark, l.themeDark),
              ])
                FigmaRow(
                  title: option.$2,
                  trailing: (_settingsController.isDark
                              ? ThemeMode.dark
                              : ThemeMode.light) ==
                          option.$1
                      ? Icon(Icons.check_rounded,
                          color: figmaIsDark(context)
                              ? figmaDarkHeading
                              : figmaPurple)
                      : const SizedBox(width: 32),
                  onTap: () => Navigator.of(sheetContext).pop(option.$1),
                ),
            ],
          ),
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
      return _profileValue(label: 'WhatsApp', value: phone);
    }
    return Row(
      children: [
        Expanded(
          child: _profileValue(
            label: 'WhatsApp',
            value: l.t('Не привязан', 'Байланбаған'),
          ),
        ),
        TextButton(
          key: const ValueKey('profile-link-phone'),
          onPressed: () async {
            if (widget.onLinkPhone != null) {
              widget.onLinkPhone!();
              return;
            }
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
}
