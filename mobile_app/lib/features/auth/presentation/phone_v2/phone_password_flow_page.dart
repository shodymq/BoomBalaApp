import 'dart:async';

import 'package:flutter/material.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../data/secret_screen.dart';
import '../../domain/password_rules.dart';
import '../../domain/phone_mask.dart';
import '../../domain/phone_password_auth.dart';
import '../../domain/recovery_handle.dart';
import '../controllers/mobile_auth_controller.dart';
import 'figma_create_password_entry.dart';
import 'figma_password_entry.dart';
import 'figma_phone_entry.dart';
import 'phone_v2_texts.dart';
import 'phone_v2_widgets.dart';

enum PhoneV2Step { phone, signIn, create, resume }

/// Auth V2 phone and password flow. Shown only behind
/// `AppEnvironment.phonePasswordV2Enabled`. After a registration it shows the
/// one-time account-key screen until the user confirms it is saved; only then
/// does the existing onboarding/consent gate take over.
class PhonePasswordFlowPage extends StatefulWidget {
  const PhonePasswordFlowPage({
    super.key,
    required this.controller,
    required this.consentVersion,
    required this.secretScreen,
    this.initialStep = PhoneV2Step.phone,
    this.initialPhone = '',
    this.recoveryPageBuilder,
    this.onPhoneOtp,
  });

  /// Builds the OTP password-recovery page. Supplied only when the app can
  /// reach the recovery endpoints; used only when the server's `phoneV2`
  /// block enables it AND lists an OTP transport.
  final Widget Function(BuildContext context, String phone)?
      recoveryPageBuilder;
  final ValueChanged<String>? onPhoneOtp;

  final MobileAuthController controller;
  final String consentVersion;
  final SecretScreen secretScreen;

  /// For tests and QA screenshots.
  final PhoneV2Step initialStep;
  final String initialPhone;

  @override
  State<PhonePasswordFlowPage> createState() => _PhonePasswordFlowPageState();
}

class _PhonePasswordFlowPageState extends State<PhonePasswordFlowPage> {
  late PhoneV2Step _step = widget.initialStep;
  PhoneV2Step _backStep = PhoneV2Step.phone;
  late final TextEditingController _phone;
  final _password = TextEditingController();
  final _handle = TextEditingController();
  final _phoneFocus = FocusNode();
  final _passwordFocus = FocusNode();
  bool _passwordError = false;
  bool _phoneError = false;
  bool _consent = false;
  bool _showPassword = false;
  Timer? _cooldownTimer;
  int _cooldown = 0;
  bool _configLoaded = false;

  MobileAuthController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _backStep = PhoneV2Step.phone;
    _phone = TextEditingController(
      text: KzPhoneMaskFormatter.format(widget.initialPhone),
    );
    _c.addListener(_onController);
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    await _c.loadPhoneV2Config();
    if (mounted) setState(() => _configLoaded = true);
  }

  @override
  void dispose() {
    _c.removeListener(_onController);
    _cooldownTimer?.cancel();
    _phoneFocus.dispose();
    _passwordFocus.dispose();
    _phone.dispose();
    _password.clear();
    _password.dispose();
    _handle.dispose();
    super.dispose();
  }

  void _onController() {
    final error = _c.phonePasswordError;
    if (error != null && error.code == 'rate_limited') {
      _startCooldown(error.retryAfterSeconds ?? 0);
    }
    if (mounted) setState(() {});
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    _cooldown = seconds;
    if (seconds <= 0) return;
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _cooldown = (_cooldown - 1).clamp(0, 1 << 30));
      if (_cooldown == 0) t.cancel();
    });
  }

  void _go(PhoneV2Step step, {PhoneV2Step? backStep}) {
    _c.clearPhonePasswordError();
    _cooldownTimer?.cancel();
    _cooldown = 0;
    setState(() {
      _backStep = backStep ?? _step;
      _step = step;
      _showPassword = false;
      _phoneError = false;
      _passwordError = false;
      // The password is never carried between steps.
      _password.clear();
    });
  }

  String? get _normalizedPhone => KzPhoneMaskFormatter.normalize(_phone.text);

  PhoneV2Config get _config => _c.phoneV2Config;

  bool get _passwordValid =>
      PasswordRules.validate(_password.text, _config.passwordPolicy) == null;

  bool get _canSubmit => !_c.isBusy && _cooldown == 0;

  Future<void> _signIn() async {
    if (!_canSubmit || !_passwordValid) return;
    final ok = await _c.signInWithPhonePassword(
      phone: _phone.text,
      password: _password.text,
    );
    if (ok && mounted) _password.clear();
  }

  Future<void> _create() async {
    if (!_canSubmit || !_passwordValid || !_consent) return;
    if (_normalizedPhone == null) {
      setState(() => _phoneError = true);
      _phoneFocus.requestFocus();
      return;
    }
    final ok = await _c.registerWithPhonePassword(
      phone: _phone.text,
      password: _password.text,
      consentVersion: widget.consentVersion,
    );
    if (ok && mounted) _password.clear();
  }

  Future<void> _resume() async {
    if (!_canSubmit || !_passwordValid) return;
    final ok = await _c.resumeWithRecoveryHandle(
      recoveryHandle: _handle.text,
      password: _password.text,
    );
    if (ok && mounted) {
      _password.clear();
      _handle.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_c.awaitingRecoveryHandleAck && _c.pendingRecoveryHandle != null) {
      return AccountKeySavePage(
        handle: _c.pendingRecoveryHandle!,
        secretScreen: widget.secretScreen,
        onConfirmed: _c.confirmRecoveryHandleSaved,
        onSignOut: _c.logout,
      );
    }
    switch (_step) {
      case PhoneV2Step.phone:
        return _buildPhone(context);
      case PhoneV2Step.signIn:
        return _buildSignIn(context);
      case PhoneV2Step.create:
        return _buildCreate(context);
      case PhoneV2Step.resume:
        return _buildResume(context);
    }
  }

  // ---- Phone entry -----------------------------------------------------------

  void _continuePhone() {
    if (_c.isBusy) return;
    if (_normalizedPhone == null) {
      setState(() => _phoneError = true);
      _phoneFocus.requestFocus();
      return;
    }
    _phoneFocus.unfocus();
    _phoneError = false;
    if (widget.onPhoneOtp != null) {
      widget.onPhoneOtp!(_phone.text);
      return;
    }
    final step = _config.loginEnabled
        ? PhoneV2Step.signIn
        : _config.registrationEnabled
            ? PhoneV2Step.create
            : PhoneV2Step.resume;
    _go(step, backStep: PhoneV2Step.phone);
  }

  Widget _buildPhone(BuildContext context) {
    final otpAvailable = widget.onPhoneOtp != null;
    final createIsPrimary =
        !otpAvailable && !_config.loginEnabled && _config.registrationEnabled;
    return FigmaPhoneEntry(
      controller: _phone,
      focusNode: _phoneFocus,
      kazakh: Localizations.localeOf(context).languageCode == 'kk',
      error: _phoneError,
      canContinue: _configLoaded &&
          _config.anyFlowEnabled &&
          _normalizedPhone != null &&
          !_c.isBusy,
      onChanged: (_) => setState(() => _phoneError = false),
      onBack: () => Navigator.of(context).maybePop(),
      onContinue: _continuePhone,
      onPassword: _configLoaded && otpAvailable && _config.loginEnabled
          ? () => _go(PhoneV2Step.signIn, backStep: PhoneV2Step.phone)
          : null,
      onCreate: _configLoaded && _config.registrationEnabled && !createIsPrimary
          ? () => _go(PhoneV2Step.create, backStep: PhoneV2Step.phone)
          : null,
    );
  }

  void _openRecovery(BuildContext context, PhoneV2Config config) {
    final builder = widget.recoveryPageBuilder;
    if (builder != null &&
        config.recoveryEnabled &&
        config.otpTransports.isNotEmpty) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (ctx) => builder(ctx, _phone.text)),
      );
    }
  }

  // ---- Password field --------------------------------------------------------

  Widget _passwordField(
    AppL10n l, {
    required bool creating,
    required VoidCallback onSubmit,
  }) {
    return AppTextField(
      key: const ValueKey('v2-password'),
      controller: _password,
      label: creating
          ? l.t('Придумайте пароль', 'Құпиясөз ойлап табыңыз')
          : l.t('Пароль', 'Құпиясөз'),
      leadingIcon: Icons.lock_outline_rounded,
      obscure: !_showPassword,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      autofillHints: [
        creating ? AutofillHints.newPassword : AutofillHints.password,
      ],
      autocorrect: false,
      enableSuggestions: false,
      onChanged: (_) {
        if (_c.phonePasswordError != null && _cooldown == 0) {
          _c.clearPhonePasswordError();
        }
        setState(() {});
      },
      suffix: IconButton(
        key: const ValueKey('v2-toggle-password'),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        tooltip: _showPassword
            ? l.t('Скрыть пароль', 'Құпиясөзді жасыру')
            : l.t('Показать пароль', 'Құпиясөзді көрсету'),
        onPressed: () => setState(() => _showPassword = !_showPassword),
        icon: Icon(
          _showPassword
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
          size: 22,
        ),
      ),
    );
  }

  Widget? _errorFor(AppL10n l, PhoneV2Context context) {
    final message = _errorText(l, context);
    if (message == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: SK.s3),
      child: PhoneV2ErrorText(message),
    );
  }

  String? _errorText(AppL10n l, PhoneV2Context context) {
    final error = _c.phonePasswordError;
    if (error == null) return null;
    return phoneV2ErrorText(
      l,
      error,
      context,
      secondsLeft: error.code == 'rate_limited' ? _cooldown : null,
    );
  }

  // ---- Enter password --------------------------------------------------------

  void _submitPassword() {
    if (!_canSubmit) return;
    if (_normalizedPhone == null) {
      setState(() => _phoneError = true);
      _phoneFocus.requestFocus();
      return;
    }
    if (!_passwordValid) {
      setState(() => _passwordError = true);
      _passwordFocus.requestFocus();
      return;
    }
    _phoneFocus.unfocus();
    _passwordFocus.unfocus();
    _signIn();
  }

  Widget _buildSignIn(BuildContext context) {
    final l = AppL10n.of(context);
    final error = _c.phonePasswordError;
    final policy = _config.passwordPolicy;
    final message = _phoneError
        ? l.t('Введите корректный номер телефона',
            'Телефон нөмірін дұрыс енгізіңіз')
        : _passwordError
            ? l.t(
                'Пароль должен содержать от ${policy.minLength} до ${policy.maxLength} символов.',
                'Құпиясөз ${policy.minLength} мен ${policy.maxLength} таңба арасында болуы керек.')
            : error == null
                ? null
                : phoneV2ErrorText(l, error, PhoneV2Context.login,
                    secondsLeft:
                        error.code == 'rate_limited' ? _cooldown : null);
    return FigmaPasswordEntry(
      phone: _phone,
      password: _password,
      phoneFocus: _phoneFocus,
      passwordFocus: _passwordFocus,
      kazakh: Localizations.localeOf(context).languageCode == 'kk',
      phoneError: _phoneError,
      passwordError: _passwordError,
      message: message,
      showPassword: _showPassword,
      canSubmit: _normalizedPhone != null && _passwordValid && _canSubmit,
      busy: _c.isBusy,
      onBack: _c.isBusy ? null : () => _go(PhoneV2Step.phone),
      onChanged: (_) {
        if (_c.phonePasswordError != null && _cooldown == 0) {
          _c.clearPhonePasswordError();
        }
        setState(() {
          _phoneError = false;
          _passwordError = false;
        });
      },
      onSubmit: _submitPassword,
      onForgot: _configLoaded &&
              _config.recoveryEnabled &&
              _config.otpTransports.isNotEmpty &&
              widget.recoveryPageBuilder != null
          ? () => _openRecovery(context, _config)
          : null,
      onCreate: _configLoaded && _config.registrationEnabled
          ? () => _go(PhoneV2Step.create, backStep: PhoneV2Step.signIn)
          : null,
      onTogglePassword: () => setState(() => _showPassword = !_showPassword),
      onUseKey: _configLoaded && _config.resumeEnabled
          ? () => _go(PhoneV2Step.resume, backStep: PhoneV2Step.signIn)
          : null,
    );
  }

  // ---- Create password -------------------------------------------------------

  Widget _buildCreate(BuildContext context) {
    final l = AppL10n.of(context);
    final min = _config.passwordPolicy.minLength;
    final len = PasswordRules.length(_password.text);
    final error = _errorText(l, PhoneV2Context.register);
    return FigmaCreatePasswordEntry(
      password: _password,
      focusNode: _passwordFocus,
      kazakh: Localizations.localeOf(context).languageCode == 'kk',
      passwordLength: len,
      minimumLength: min,
      maximumLength: _config.passwordPolicy.maxLength,
      showPassword: _showPassword,
      passwordError: _passwordError,
      message: error,
      consent: _consent,
      busy: _c.isBusy,
      canSubmit: _passwordValid && _consent && _canSubmit,
      onBack: _c.isBusy ? null : () => _go(_backStep),
      onChanged: (_) {
        if (_c.phonePasswordError != null && _cooldown == 0) {
          _c.clearPhonePasswordError();
        }
        setState(() => _passwordError = false);
      },
      onTogglePassword: () => setState(() => _showPassword = !_showPassword),
      onConsentChanged: (value) => setState(() => _consent = value),
      onSubmit: _create,
    );
  }

  // ---- Resume by account key -------------------------------------------------

  bool get _handleLooksMistyped {
    final n = RecoveryHandleFormat.normalizeInput(_handle.text);
    return n.length >= 10 && !RecoveryHandleFormat.isValid(n);
  }

  Widget _buildResume(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    final error = _errorFor(l, PhoneV2Context.resume);
    return PhoneV2Scaffold(
      title: l.t('Вход по ключу аккаунта', 'Аккаунт кілтімен кіру'),
      subtitle: l.t(
        'Ключ вернёт вас в тот же ограниченный аккаунт вместе с паролем. Он не даёт прав на номер телефона.',
        'Кілт сізді құпиясөзбен бірге сол шектеулі аккаунтқа қайтарады. Ол телефон нөміріне құқық бермейді.',
      ),
      onBack: _c.isBusy
          ? null
          : () {
              if (widget.initialStep == PhoneV2Step.resume) {
                Navigator.of(context).maybePop();
              } else {
                _go(_backStep);
              }
            },
      children: [
        AppTextField(
          key: const ValueKey('v2-handle'),
          controller: _handle,
          label: l.t('Ключ аккаунта', 'Аккаунт кілті'),
          leadingIcon: Icons.key_outlined,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.next,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() {}),
        ),
        if (_handleLooksMistyped)
          Padding(
            padding: const EdgeInsets.only(top: SK.s2),
            child: Text(
              l.t(
                'Проверьте ключ: похоже, где-то опечатка.',
                'Кілтті тексеріңіз: қате жіберілген сияқты.',
              ),
              key: const ValueKey('v2-handle-typo'),
              style: SKTextStyles.small.copyWith(color: c.danger),
            ),
          ),
        const SizedBox(height: SK.s4),
        _passwordField(l, creating: false, onSubmit: _resume),
        if (error != null) error,
        const SizedBox(height: SK.s2),
        Text(
          l.t(
            AppEnvironment.socialAuthEnabled
                ? 'Нет ни ключа, ни пароля? Тогда вернуть этот аккаунт нельзя. Войдите через Google или создайте новый.'
                : 'Нет ни ключа, ни пароля? Тогда вернуть этот аккаунт нельзя. Создайте новый.',
            AppEnvironment.socialAuthEnabled
                ? 'Кілт те, құпиясөз де жоқ па? Онда бұл аккаунтты қайтару мүмкін емес. Google арқылы кіріңіз немесе жаңасын құрыңыз.'
                : 'Кілт те, құпиясөз де жоқ па? Онда бұл аккаунтты қайтару мүмкін емес. Жаңасын құрыңыз.',
          ),
          style: SKTextStyles.small.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: SK.s4),
        PhoneV2PrimaryButton(
          key: const ValueKey('v2-resume-submit'),
          label: l.t('Войти', 'Кіру'),
          busy: _c.isBusy,
          onPressed: (RecoveryHandleFormat.isValid(
                    RecoveryHandleFormat.normalizeInput(_handle.text),
                  ) &&
                  _passwordValid &&
                  _canSubmit)
              ? _resume
              : null,
        ),
      ],
    );
  }
}

/// One-time display of the account key. FLAG_SECURE is on only while this
/// screen is open; the key is never logged or persisted by this widget.
class AccountKeySavePage extends StatefulWidget {
  const AccountKeySavePage({
    super.key,
    required this.handle,
    required this.secretScreen,
    required this.onConfirmed,
    this.onSignOut,
  });

  final String handle;
  final SecretScreen secretScreen;
  final VoidCallback onConfirmed;

  /// Leaving is never blocked by the confirmation (contract §8 B2).
  final VoidCallback? onSignOut;

  @override
  State<AccountKeySavePage> createState() => _AccountKeySavePageState();
}

class _AccountKeySavePageState extends State<AccountKeySavePage> {
  bool _saved = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    widget.secretScreen.setSecure(true);
  }

  @override
  void dispose() {
    widget.secretScreen.setSecure(false);
    final screen = widget.secretScreen;
    if (screen is PlatformSecretScreen) screen.clearNow();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    return PopScope(
      // No way out without confirming: the key is shown only once.
      canPop: false,
      child: PhoneV2Scaffold(
        title: l.t('Сохраните ключ аккаунта', 'Аккаунт кілтін сақтаңыз'),
        subtitle: l.t(
          'Сохраните ключ: он понадобится, если вход по номеру перестанет работать. Мы покажем его только один раз. Ключ вместе с паролем вернёт вас в ТОТ ЖЕ ограниченный аккаунт, если вы потеряете доступ. Он не даёт прав на номер телефона и не то же самое, что резервный код.',
          'Кілтті сақтаңыз: нөмір арқылы кіру жұмыс істемей қалса, ол қажет болады. Біз оны тек бір рет көрсетеміз. Қолжетімділік жоғалса, кілт құпиясөзбен бірге сізді СОЛ шектеулі аккаунтқа қайтарады. Ол телефон нөміріне құқық бермейді және резервтік кодпен бірдей емес.',
        ),
        children: [
          Container(
            key: const ValueKey('v2-key-card'),
            padding: const EdgeInsets.all(SK.s4),
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(SKRadius.md),
              border: Border.all(color: c.hairline),
            ),
            child: Semantics(
              label: l.t('Ключ аккаунта', 'Аккаунт кілті'),
              child: Text(
                RecoveryHandleFormat.display(widget.handle),
                key: const ValueKey('v2-key-text'),
                style: SKTextStyles.mono.copyWith(
                  fontSize: 18,
                  color: c.textPrimary,
                  height: 1.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: SK.s3),
          Text(
            l.t(
              'Запишите на бумаге или сохраните в менеджере паролей. При удалении приложения ключ на телефоне не сохранится.',
              'Қағазға жазып қойыңыз немесе құпиясөз менеджеріне сақтаңыз. Қолданба жойылса, телефондағы кілт сақталмайды.',
            ),
            style: SKTextStyles.body.copyWith(color: c.textSecondary),
          ),
          const SizedBox(height: SK.s4),
          PhoneV2PrimaryButton(
            key: const ValueKey('v2-key-copy'),
            label: _copied
                ? l.t('Скопировано', 'Көшірілді')
                : l.t('Скопировать', 'Көшіру'),
            variant: BBButtonVariant.outline,
            onPressed: () async {
              await widget.secretScreen.copySensitive(widget.handle);
              if (mounted) setState(() => _copied = true);
            },
          ),
          if (_copied)
            Padding(
              padding: const EdgeInsets.only(top: SK.s2),
              child: Text(
                l.t(
                  'Буфер обмена будет очищен через минуту.',
                  'Буфер бір минуттан кейін тазаланады.',
                ),
                style: SKTextStyles.small.copyWith(color: c.textSecondary),
              ),
            ),
          if (widget.secretScreen.canShare) ...[
            const SizedBox(height: SK.s3),
            PhoneV2PrimaryButton(
              key: const ValueKey('v2-key-share'),
              label: l.t('Поделиться', 'Бөлісу'),
              variant: BBButtonVariant.outline,
              onPressed: () => widget.secretScreen.share(widget.handle),
            ),
          ],
          const SizedBox(height: SK.s4),
          InkWell(
            key: const ValueKey('v2-key-saved'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _saved = !_saved),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Checkbox(
                    value: _saved,
                    onChanged: (v) => setState(() => _saved = v ?? false),
                  ),
                  Expanded(
                    child: Text(
                      l.t(
                        'Я сохранил(а) ключ аккаунта в надёжном месте',
                        'Мен аккаунт кілтін сенімді жерге сақтадым',
                      ),
                      style: SKTextStyles.body.copyWith(color: c.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: SK.s3),
          PhoneV2PrimaryButton(
            key: const ValueKey('v2-key-continue'),
            label: l.t('Продолжить', 'Жалғастыру'),
            onPressed: _saved ? widget.onConfirmed : null,
          ),
          if (widget.onSignOut != null)
            PhoneV2LinkButton(
              key: const ValueKey('v2-key-signout'),
              label: l.t('Выйти из аккаунта', 'Аккаунттан шығу'),
              onPressed: widget.onSignOut,
            ),
        ],
      ),
    );
  }
}
