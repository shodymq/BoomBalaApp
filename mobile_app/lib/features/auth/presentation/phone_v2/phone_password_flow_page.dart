import 'dart:async';
import 'package:url_launcher/url_launcher.dart';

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
import 'phone_v2_texts.dart';
import 'phone_v2_widgets.dart';

enum PhoneV2Step { age, phone, gateway, signIn, create, resume }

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
  bool _consent = false;
  bool _adult = false;
  bool _terms = false;
  final _lastName = TextEditingController();
  final _firstName = TextEditingController();
  final _patronymic = TextEditingController();
  bool _patronymicAbsent = false;
  bool _documentsOutdated = false;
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
    _phone.dispose();
    _password.clear();
    _password.dispose();
    _handle.dispose();
    _lastName.dispose();
    _firstName.dispose();
    _patronymic.dispose();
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

  bool get _namesValid =>
      _lastName.text.trim().isNotEmpty &&
      _firstName.text.trim().isNotEmpty &&
      (_patronymicAbsent || _patronymic.text.trim().isNotEmpty);

  bool get _createReady =>
      _passwordValid && _consent && _adult && _terms && _namesValid;

  /// Legal 2.3 wire contract (`POST /auth/phone/password/register`, strict
  /// JSON, one request, no pre-submit transport of the entered data). The
  /// server owns document hashes and timestamps; the client sends only the
  /// approved version pair and the locale in which Consent A was shown.
  Map<String, Object?> _legalExtras() {
    final patronymic = _patronymicAbsent ? null : _patronymic.text.trim();
    return {
      'givenName': _firstName.text.trim(),
      'familyName': _lastName.text.trim(),
      'patronymic': patronymic,
      'patronymicAbsent': _patronymicAbsent,
      'adultConfirmed': true,
      'consentAccepted': true,
      'termsAccepted': true,
      'consentLocale': AppL10n.of(context).isKk ? 'kk' : 'ru',
      'termsVersion': AppEnvironment.termsVersion,
    };
  }

  Future<void> _create() async {
    if (!_canSubmit || !_createReady) return;
    final ok = await _c.registerWithPhonePassword(
      phone: _phone.text,
      password: _password.text,
      consentVersion: widget.consentVersion,
      extras: _legalExtras(),
    );
    if (ok) {
      if (mounted) _password.clear();
      return;
    }
    if (_c.phonePasswordError?.code == 'consent_outdated') {
      // The approved document pair changed: refresh it and make the user
      // accept both documents again (never reuse a stale acceptance).
      setState(() {
        _consent = false;
        _terms = false;
        _documentsOutdated = true;
      });
      await _c.loadPhoneV2Config();
    }
  }

  Future<void> _openLegal(bool privacy) async {
    final kk = AppL10n.of(context).isKk;
    final url = AppEnvironment.legalUrl(privacy: privacy, kk: kk);
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _checkRow({
    required Key key,
    required bool value,
    required ValueChanged<bool> onChanged,
    required String text,
    String? linkText,
    VoidCallback? onLink,
  }) {
    final c = SKTheme.of(context).colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Checkbox(
            key: key,
            value: value,
            onChanged: (v) => onChanged(v ?? false),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(!value),
              child: Text.rich(
                TextSpan(
                  text: text,
                  style: SKTextStyles.body.copyWith(color: c.textPrimary),
                  children: [
                    if (linkText != null && onLink != null)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.baseline,
                        baseline: TextBaseline.alphabetic,
                        child: GestureDetector(
                          key: ValueKey('${key.toString()}-link'),
                          onTap: onLink,
                          child: Text(
                            ' $linkText',
                            style: SKTextStyles.body.copyWith(
                              color: c.cta,
                              decoration: TextDecoration.underline,
                            ),
                          ),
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
      case PhoneV2Step.age:
        return _buildAge(context);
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

  Widget _buildAge(BuildContext context) {
    final l = AppL10n.of(context);
    return PhoneV2Scaffold(
      title: l.t('Только для взрослых', 'Тек ересектерге арналған'),
      subtitle: l.t(
        'Приложение предназначено для пользователей от 18 лет.',
        'Қолданба 18 жастан асқан пайдаланушыларға арналған.',
      ),
      children: [
        _checkRow(
          key: const ValueKey('v2-age-gate'),
          value: _adult,
          onChanged: (v) => setState(() => _adult = v),
          text: l.t('Мне исполнилось 18 лет', 'Мен 18 жасқа толдым'),
        ),
        const SizedBox(height: SK.s4),
        PhoneV2PrimaryButton(
          key: const ValueKey('v2-age-continue'),
          label: l.t('Продолжить', 'Жалғастыру'),
          onPressed: _adult ? () => _go(PhoneV2Step.phone) : null,
        ),
      ],
    );
  }

  Widget _buildPhone(BuildContext context) {
    final l = AppL10n.of(context);
    return PhoneV2Scaffold(
      title: l.t('Ваш номер телефона', 'Телефон нөміріңіз'),
      subtitle: l.t(
        'Номер казахстанского оператора.',
        'Қазақстан операторының нөмірі.',
      ),
      onBack: () => Navigator.of(context).maybePop(),
      children: [
        AppTextField(
          key: const ValueKey('v2-phone'),
          controller: _phone,
          label: l.t('Номер телефона', 'Телефон нөмірі'),
          hint: '+7 (7XX) XXX-XX-XX',
          leadingIcon: Icons.phone_outlined,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          inputFormatters: const [KzPhoneMaskFormatter()],
          autofillHints: const [AutofillHints.telephoneNumber],
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: SK.s5),
        PhoneV2PrimaryButton(
          key: const ValueKey('v2-phone-continue'),
          label: l.t('Продолжить', 'Жалғастыру'),
          onPressed:
              _normalizedPhone == null ? null : () => _go(PhoneV2Step.gateway),
        ),
      ],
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

  Widget _buildSignIn(BuildContext context) {
    final l = AppL10n.of(context);
    final error = _errorFor(l, PhoneV2Context.login);
    return PhoneV2Scaffold(
      title: l.t('Введите пароль', 'Құпиясөзді енгізіңіз'),
      subtitle: _phone.text,
      onBack: _c.isBusy ? null : () => _go(PhoneV2Step.gateway),
      children: [
        _passwordField(l, creating: false, onSubmit: _signIn),
        if (error != null) error,
        if (error != null && _config.resumeEnabled)
          PhoneV2LinkButton(
            key: const ValueKey('v2-signin-use-key'),
            label: l.t('Войти по ключу аккаунта', 'Аккаунт кілтімен кіру'),
            onPressed: () => _go(PhoneV2Step.resume),
          ),
        const SizedBox(height: SK.s5),
        PhoneV2PrimaryButton(
          key: const ValueKey('v2-signin-submit'),
          label: l.t('Войти', 'Кіру'),
          busy: _c.isBusy,
          onPressed: (_passwordValid && _canSubmit) ? _signIn : null,
        ),
      ],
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
        AppTextField(
          key: const ValueKey('v2-last-name'),
          controller: _lastName,
          label: l.t('Фамилия', 'Тегі'),
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.familyName],
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: SK.s2),
        AppTextField(
          key: const ValueKey('v2-first-name'),
          controller: _firstName,
          label: l.t('Имя', 'Аты'),
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.givenName],
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: SK.s2),
        AppTextField(
          key: const ValueKey('v2-patronymic'),
          controller: _patronymic,
          label: l.t('Отчество', 'Әкесінің аты'),
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        _checkRow(
          key: const ValueKey('v2-patronymic-absent'),
          value: _patronymicAbsent,
          onChanged: (v) => setState(() {
            _patronymicAbsent = v;
            if (v) _patronymic.clear();
          }),
          text: l.t(
            'Нет отчества по документу',
            'Құжат бойынша әкесінің аты жоқ',
          ),
        ),
        const SizedBox(height: SK.s3),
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
        if (!_adult)
          _checkRow(
            key: const ValueKey('v2-adult'),
            value: _adult,
            onChanged: (v) => setState(() => _adult = v),
            text: l.t('Мне исполнилось 18 лет', 'Мен 18 жасқа толдым'),
          ),
        _checkRow(
          key: const ValueKey('v2-consent'),
          value: _consent,
          onChanged: (v) => setState(() => _consent = v),
          text: l.t(
            'Я согласен(на) на обработку персональных данных.',
            'Жеке деректерді өңдеуге келісемін.',
          ),
          linkText: AppEnvironment.legalUrl(privacy: true, kk: l.isKk).isEmpty
              ? null
              : l.t('Политика конфиденциальности', 'Құпиялылық саясаты'),
          onLink: () => _openLegal(true),
        ),
        _checkRow(
          key: const ValueKey('v2-terms'),
          value: _terms,
          onChanged: (v) => setState(() => _terms = v),
          text: l.t(
            'Я принимаю условия использования.',
            'Пайдалану шарттарын қабылдаймын.',
          ),
          linkText: AppEnvironment.legalUrl(privacy: false, kk: l.isKk).isEmpty
              ? null
              : l.t('Пользовательское соглашение', 'Пайдаланушы келісімі'),
          onLink: () => _openLegal(false),
        ),
        if (_documentsOutdated)
          Padding(
            key: const ValueKey('v2-documents-outdated'),
            padding: const EdgeInsets.only(top: SK.s3),
            child: PhoneV2ErrorText(
              l.t(
                'Документы обновились. Прочитайте и примите их заново.',
                'Құжаттар жаңарды. Оларды қайта оқып, қабылдаңыз.',
              ),
            ),
          ),
        if (error != null && _c.phonePasswordError?.code != 'consent_outdated')
          error,
        const SizedBox(height: SK.s4),
        PhoneV2PrimaryButton(
          key: const ValueKey('v2-create-submit'),
          label: l.t('Создать аккаунт', 'Аккаунт құру'),
          busy: _c.isBusy,
          onPressed: (_createReady && _canSubmit) ? _create : null,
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
