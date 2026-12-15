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
import 'figma_password_entry.dart';
import 'figma_phone_entry.dart';
import 'phone_v2_texts.dart';
import 'phone_v2_widgets.dart';

enum PhoneV2Step { phone, gateway, signIn, create, resume }

/// Auth V2 (phone + password) flow: Phone Entry -> universal Password Gateway
/// -> Enter Password / Create Password / Resume. Shown only behind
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
  });

  /// Builds the OTP password-recovery page. Supplied only when the app can
  /// reach the recovery endpoints; used only when the server's `phoneV2`
  /// block enables it AND lists an OTP transport. Otherwise the honest
  /// "unavailable" dialog is shown (no fake flow).
  final Widget Function(BuildContext context, String phone)?
      recoveryPageBuilder;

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

  void _go(PhoneV2Step step) {
    _c.clearPhonePasswordError();
    _cooldownTimer?.cancel();
    _cooldown = 0;
    setState(() {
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
      case PhoneV2Step.gateway:
        return _buildGateway(context);
      case PhoneV2Step.signIn:
        return _buildSignIn(context);
      case PhoneV2Step.create:
        return _buildCreate(context);
      case PhoneV2Step.resume:
        return _buildResume(context);
    }
  }

  // ---- Phone entry -----------------------------------------------------------

  void _continuePhone(PhoneV2Step step) {
    if (_c.isBusy) return;
    if (_normalizedPhone == null) {
      setState(() => _phoneError = true);
      _phoneFocus.requestFocus();
      return;
    }
    _phoneFocus.unfocus();
    _phoneError = false;
    _go(step);
  }

  Widget _buildPhone(BuildContext context) {
    return FigmaPhoneEntry(
      controller: _phone,
      focusNode: _phoneFocus,
      kazakh: Localizations.localeOf(context).languageCode == 'kk',
      error: _phoneError,
      canContinue: _normalizedPhone != null && !_c.isBusy,
      onChanged: (_) => setState(() => _phoneError = false),
      onBack: () => Navigator.of(context).maybePop(),
      onContinue: () => _continuePhone(PhoneV2Step.gateway),
      onPassword: _configLoaded && _config.loginEnabled
          ? () => _continuePhone(PhoneV2Step.signIn)
          : null,
    );
  }

  // ---- Password Gateway ------------------------------------------------------

  Widget _buildGateway(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    final config = _config;
    final unavailable = _configLoaded && !config.anyFlowEnabled;
    return PhoneV2Scaffold(
      title: l.t('Вход по номеру', 'Нөмір арқылы кіру'),
      onBack: () => _go(PhoneV2Step.phone),
      children: [
        Row(
          children: [
            Icon(Icons.phone_outlined, size: 20, color: c.textSecondary),
            const SizedBox(width: SK.s2),
            Expanded(
              child: Text(
                _phone.text,
                key: const ValueKey('v2-gateway-phone'),
                style: SKTextStyles.bodyL.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        PhoneV2LinkButton(
          key: const ValueKey('v2-change-phone'),
          label: l.t('Изменить номер', 'Нөмірді өзгерту'),
          onPressed: () => _go(PhoneV2Step.phone),
        ),
        const SizedBox(height: SK.s3),
        if (!_configLoaded)
          const Center(child: CircularProgressIndicator())
        else if (unavailable) ...[
          PhoneV2ErrorText(
            phoneV2ErrorText(
              l,
              _c.phonePasswordError ??
                  const PhonePasswordException('feature_unavailable'),
              PhoneV2Context.login,
            ),
          ),
          const SizedBox(height: SK.s3),
          PhoneV2PrimaryButton(
            key: const ValueKey('v2-config-retry'),
            label: l.t('Повторить', 'Қайталау'),
            variant: BBButtonVariant.outline,
            onPressed: () {
              setState(() => _configLoaded = false);
              _loadConfig();
            },
          ),
        ] else ...[
          if (config.loginEnabled) ...[
            PhoneV2PrimaryButton(
              key: const ValueKey('v2-gateway-signin'),
              label: l.t('Войти', 'Кіру'),
              onPressed: () => _go(PhoneV2Step.signIn),
            ),
            const SizedBox(height: SK.s3),
          ],
          if (config.registrationEnabled) ...[
            PhoneV2PrimaryButton(
              key: const ValueKey('v2-gateway-create'),
              label: l.t('Создать аккаунт', 'Аккаунт құру'),
              variant: BBButtonVariant.outline,
              onPressed: () => _go(PhoneV2Step.create),
            ),
            const SizedBox(height: SK.s2),
          ],
          if (config.resumeEnabled)
            PhoneV2LinkButton(
              key: const ValueKey('v2-gateway-resume'),
              label: l.t('Войти по ключу аккаунта', 'Аккаунт кілтімен кіру'),
              onPressed: () => _go(PhoneV2Step.resume),
            ),
        ],
        // Always visible (no-OTP builds included). Phone recovery is not part
        // of this build, so it answers honestly instead of faking a flow.
        if (_configLoaded)
          PhoneV2LinkButton(
            key: const ValueKey('v2-gateway-forgot'),
            label: l.t('Не помню пароль', 'Құпиясөзді ұмыттым'),
            onPressed: () => _openRecovery(context, config),
          ),
      ],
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
      return;
    }
    _showRecoveryInfo(context);
  }

  // Password recovery itself is a separate, later change.
  void _showRecoveryInfo(BuildContext context) {
    final l = AppL10n.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.t('Восстановление пароля', 'Құпиясөзді қалпына келтіру')),
        content: Text(
          key: const ValueKey('v2-recovery-info'),
          l.t(
            AppEnvironment.socialAuthEnabled
                ? 'Восстановление пароля по телефону сейчас недоступно.\n\nЕсли вы входили через Google или Apple, используйте этот способ.\n\nЕсли у вас есть ключ аккаунта: ключ вместе с паролем возвращает в свой ограниченный аккаунт, но не заменяет забытый пароль.'
                : 'Восстановление пароля по телефону сейчас недоступно.\n\nЕсли у вас есть ключ аккаунта: ключ вместе с паролем возвращает в свой ограниченный аккаунт, но не заменяет забытый пароль.',
            AppEnvironment.socialAuthEnabled
                ? 'Телефон арқылы құпиясөзді қалпына келтіру қазір қолжетімсіз.\n\nЕгер Google немесе Apple арқылы кірген болсаңыз, сол тәсілді қолданыңыз.\n\nАккаунт кілтіңіз болса: кілт құпиясөзбен бірге өз шектеулі аккаунтыңызға қайтарады, бірақ ұмытқан құпиясөзді алмастырмайды.'
                : 'Телефон арқылы құпиясөзді қалпына келтіру қазір қолжетімсіз.\n\nАккаунт кілтіңіз болса: кілт құпиясөзбен бірге өз шектеулі аккаунтыңызға қайтарады, бірақ ұмытқан құпиясөзді алмастырмайды.',
          ),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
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
    final e = _c.phonePasswordError;
    if (e == null) return null;
    return Padding(
      padding: const EdgeInsets.only(top: SK.s3),
      child: PhoneV2ErrorText(
        phoneV2ErrorText(
          l,
          e,
          context,
          secondsLeft: e.code == 'rate_limited' ? _cooldown : null,
        ),
      ),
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
      onBack: _c.isBusy ? null : () => _go(PhoneV2Step.gateway),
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
      onForgot: () {
        if (_normalizedPhone == null) {
          setState(() => _phoneError = true);
          _phoneFocus.requestFocus();
          return;
        }
        _openRecovery(context, _config);
      },
      onTogglePassword: () => setState(() => _showPassword = !_showPassword),
      onUseKey: error != null && _config.resumeEnabled
          ? () => _go(PhoneV2Step.resume)
          : null,
    );
  }

  // ---- Create password -------------------------------------------------------

  Widget _buildCreate(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    final min = _config.passwordPolicy.minLength;
    final len = PasswordRules.length(_password.text);
    final error = _errorFor(l, PhoneV2Context.register);
    return PhoneV2Scaffold(
      title: l.t('Создайте пароль', 'Құпиясөз құрыңыз'),
      subtitle: _phone.text,
      onBack: _c.isBusy ? null : () => _go(PhoneV2Step.gateway),
      children: [
        _passwordField(l, creating: true, onSubmit: _create),
        const SizedBox(height: SK.s2),
        Text(
          l.t(
            'Не короче $min символов. Правил про цифры и заглавные нет: подойдёт фраза из нескольких слов. Менеджер паролей и вставка работают.',
            'Кемінде $min таңба. Сан мен бас әріпке талап жоқ: бірнеше сөзден тұратын тіркес жарайды. Құпиясөз менеджері мен қою жұмыс істейді.',
          ),
          style: SKTextStyles.small.copyWith(color: c.textSecondary),
        ),
        const SizedBox(height: SK.s1),
        Text(
          l.t('Введено: $len из $min', 'Енгізілді: $len / $min'),
          key: const ValueKey('v2-length'),
          style: SKTextStyles.small.copyWith(
            color: len >= min ? c.cta : c.textTertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (len > _config.passwordPolicy.maxLength) ...[
          const SizedBox(height: SK.s2),
          PhoneV2ErrorText(
            l.t(
              'Пароль слишком длинный: не больше ${_config.passwordPolicy.maxLength} символов.',
              'Құпиясөз тым ұзын: ${_config.passwordPolicy.maxLength} таңбадан аспауы керек.',
            ),
          ),
        ],
        const SizedBox(height: SK.s4),
        InkWell(
          key: const ValueKey('v2-consent'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _consent = !_consent),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  value: _consent,
                  onChanged: (v) => setState(() => _consent = v ?? false),
                ),
                Expanded(
                  child: Text(
                    l.t(
                      'Я согласен(на) на обработку персональных данных',
                      'Жеке деректерді өңдеуге келісемін',
                    ),
                    style: SKTextStyles.body.copyWith(color: c.textPrimary),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (error != null) error,
        const SizedBox(height: SK.s4),
        PhoneV2PrimaryButton(
          key: const ValueKey('v2-create-submit'),
          label: l.t('Создать аккаунт', 'Аккаунт құру'),
          busy: _c.isBusy,
          onPressed:
              (_passwordValid && _consent && _canSubmit) ? _create : null,
        ),
      ],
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
          : () => _go(
                _normalizedPhone == null
                    ? PhoneV2Step.phone
                    : PhoneV2Step.gateway,
              ),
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
