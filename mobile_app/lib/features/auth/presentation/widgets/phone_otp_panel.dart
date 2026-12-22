import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../domain/kz_phone.dart';
import '../../domain/otp_challenge.dart';
import '../../domain/phone_auth.dart';

/// Localised text for a failed WhatsApp-OTP step. Kazakh strings need native
/// review before store release.
String phoneAuthMessage(AppL10n l, PhoneAuthException e) {
  switch (e.code) {
    case 'invalid_phone':
      return l.t(
        'Введите казахстанский мобильный номер, например +7 701 123 45 67.',
        'Қазақстандық ұялы нөмірді енгізіңіз, мысалы +7 701 123 45 67.',
      );
    // New messages below are Russian in both locales until a native Kazakh
    // review provides approved translations.
    case 'otp_undeliverable':
      const undeliverable =
          'Не удалось доставить код в WhatsApp. Проверьте номер, '
          'обновите WhatsApp или войдите через Google.';
      return l.t(undeliverable, undeliverable);
    case 'use_linked_sign_in':
      const linked = 'Этот номер привязан к аккаунту с входом через Google или '
          'Apple. Войдите тем же способом.';
      return l.t(linked, linked);
    case 'phone_recovery_review_required':
      const dormant = 'Аккаунтом с этим номером давно не пользовались. Для '
          'безопасности восстановите доступ через поддержку.';
      return l.t(dormant, dormant);
    case 'phone_registration_closed':
      const closed = 'Регистрация по номеру телефона пока недоступна. Войдите '
          'через Google или Apple.';
      return l.t(closed, closed);
    case 'invalid_otp':
      return l.t(
        'Неверный или просроченный код.',
        'Код қате немесе мерзімі өткен.',
      );
    case 'otp_rate_limited':
      return l.t(
        'Слишком много запросов. Попробуйте позже.',
        'Сұрау тым көп. Кейінірек қайталап көріңіз.',
      );
    case 'otp_temporarily_unavailable':
    case 'otp_delivery_failed':
    case 'phone_auth_disabled':
      return l.t(
        'Код сейчас недоступен. Войдите через Google или попробуйте позже.',
        'Код қазір қолжетімсіз. Google арқылы кіріңіз немесе кейінірек қайталаңыз.',
      );
    case 'phone_already_in_use':
      return l.t(
        'Этот номер уже используется в другом аккаунте.',
        'Бұл нөмір басқа аккаунтта қолданылып жатыр.',
      );
    case 'phone_already_linked':
      return l.t(
        'К аккаунту уже привязан другой номер.',
        'Аккаунтқа басқа нөмір байланған.',
      );
    case 'phone_not_verified_owner':
      return l.t(
        'Этот номер нельзя использовать для входа. Обратитесь в центр.',
        'Бұл нөмірмен кіруге болмайды. Орталыққа хабарласыңыз.',
      );
    case 'reauthentication_failed':
      return l.t(
        'Подтверждение не удалось. Запросите новый код.',
        'Растау сәтсіз. Жаңа код сұраңыз.',
      );
    case 'network':
      return l.t(
        'Нет связи с сервером. Проверьте интернет.',
        'Серверге қосылу мүмкін емес. Интернетті тексеріңіз.',
      );
    default:
      return l.t(
        'Не удалось выполнить действие. Попробуйте позже.',
        'Әрекет орындалмады. Кейінірек қайталаңыз.',
      );
  }
}

/// Phone entry -> 6-digit code entry with a resend countdown. The panel is
/// transport-agnostic: callers decide what "request" and "verify" mean
/// (sign-in, link, deletion re-authentication).
class PhoneOtpPanel extends StatefulWidget {
  const PhoneOtpPanel({
    super.key,
    required this.requestCode,
    required this.verifyCode,
    required this.onDone,
    this.askPhone = true,
    this.submitLabel,
    this.hint,
    this.initialPhone = '',
  });

  /// [phone] is `+7XXXXXXXXXX`, or empty when [askPhone] is false.
  final Future<OtpChallenge> Function(String phone, String locale) requestCode;
  final Future<void> Function(OtpChallenge challenge, String code) verifyCode;
  final VoidCallback onDone;
  final bool askPhone;
  final String? submitLabel;
  final String? hint;
  final String initialPhone;

  @override
  State<PhoneOtpPanel> createState() => _PhoneOtpPanelState();
}

class _PhoneOtpPanelState extends State<PhoneOtpPanel> {
  late final _phone = TextEditingController(text: widget.initialPhone);
  final _code = TextEditingController();
  OtpChallenge? _challenge;
  String? _error;
  var _busy = false;
  var _secondsLeft = 0;
  Timer? _timer;
  var _autoRequested = false;

  @override
  void initState() {
    super.initState();
    if (!widget.askPhone) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _request());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.clear();
    _code.dispose();
    super.dispose();
  }

  String get _locale =>
      Localizations.localeOf(context).languageCode == 'kk' ? 'kk' : 'ru';

  void _startCountdown(Duration d) {
    _timer?.cancel();
    setState(() => _secondsLeft = d.inSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _secondsLeft = (_secondsLeft - 1).clamp(0, 1 << 30));
      if (_secondsLeft == 0) t.cancel();
    });
  }

  Future<void> _request() async {
    if (_busy) return;
    final l = AppL10n.of(context);
    String phone = '';
    if (widget.askPhone) {
      final normalized = normalizeKzMobile(_phone.text);
      if (normalized == null) {
        setState(
          () => _error = phoneAuthMessage(
            l,
            const PhoneAuthException('invalid_phone'),
          ),
        );
        return;
      }
      phone = normalized;
    }
    setState(() {
      _busy = true;
      _error = null;
      _autoRequested = true;
    });
    try {
      final challenge = await widget.requestCode(phone, _locale);
      if (!mounted) return;
      _code.clear();
      setState(() => _challenge = challenge);
      _startCountdown(challenge.resendAfter);
    } on PhoneAuthException catch (e) {
      if (mounted) setState(() => _error = phoneAuthMessage(l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final challenge = _challenge;
    if (_busy || challenge == null) return;
    final l = AppL10n.of(context);
    if (!RegExp(r'^\d{6}$').hasMatch(_code.text)) {
      setState(
        () => _error = l.t(
          'Введите 6 цифр из WhatsApp.',
          'WhatsApp-тағы 6 санды енгізіңіз.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.verifyCode(challenge, _code.text);
      if (mounted) widget.onDone();
    } on PhoneAuthException catch (e) {
      if (mounted) setState(() => _error = phoneAuthMessage(l, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final colors = SKTheme.of(context).colors;
    final codeStep = _challenge != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!codeStep && widget.askPhone) ...[
          Text(
            widget.hint ??
                l.t(
                  'Мы отправим код в WhatsApp на этот номер.',
                  'Кодты осы нөмірдің WhatsApp-на жібереміз.',
                ),
            style: SKTextStyles.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: SK.s4),
          AppTextField(
            key: const ValueKey('phone-otp-phone'),
            controller: _phone,
            label: l.t('Номер телефона', 'Телефон нөмірі'),
            hint: '+7 701 123 45 67',
            leadingIcon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            errorText: null,
          ),
        ] else if (!codeStep) ...[
          Text(
            _autoRequested
                ? l.t(
                    'Отправляем код в WhatsApp…',
                    'Кодты WhatsApp-қа жібереміз…',
                  )
                : '',
            style: SKTextStyles.body.copyWith(color: colors.textSecondary),
          ),
        ] else ...[
          Text(
            l.t('Введите код из WhatsApp.', 'WhatsApp-тағы кодты енгізіңіз.'),
            style: SKTextStyles.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: SK.s4),
          AppTextField(
            key: const ValueKey('phone-otp-code'),
            controller: _code,
            label: l.t('Код', 'Код'),
            hint: '000000',
            leadingIcon: Icons.lock_outline,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: SK.s3),
          Text(
            _error!,
            key: const ValueKey('phone-otp-error'),
            style: SKTextStyles.body.copyWith(color: colors.danger),
          ),
        ],
        const SizedBox(height: SK.s5),
        PrimaryButton(
          key: const ValueKey('phone-otp-submit'),
          label: codeStep
              ? (widget.submitLabel ?? l.t('Подтвердить', 'Растау'))
              : l.t('Получить код', 'Код алу'),
          icon: codeStep ? Icons.check_circle_outline : Icons.chat_outlined,
          onPressed: _busy ? null : (codeStep ? _verify : _request),
        ),
        if (codeStep) ...[
          const SizedBox(height: SK.s2),
          Center(
            child: TextButton(
              key: const ValueKey('phone-otp-resend'),
              onPressed: (_busy || _secondsLeft > 0) ? null : _request,
              child: Text(
                _secondsLeft > 0
                    ? l.t(
                        'Отправить снова через $_secondsLeft с',
                        'Қайта жіберу: $_secondsLeft с',
                      )
                    : l.t('Отправить код снова', 'Кодты қайта жіберу'),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Modal wrapper in the same style as the other auth sheets.
Future<void> showPhoneOtpSheet(
  BuildContext context, {
  required String title,
  required Future<OtpChallenge> Function(String phone, String locale)
      requestCode,
  required Future<void> Function(OtpChallenge challenge, String code)
      verifyCode,
  bool askPhone = true,
  String? submitLabel,
  String? hint,
  String initialPhone = '',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: SKTheme.of(context).colors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(SKRadius.xl)),
    ),
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.fromLTRB(
        SK.s5,
        SK.s5,
        SK.s5,
        SK.s5 + MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: SKTextStyles.d2.copyWith(
                  color: SKColors.grape800,
                  fontSize: 24,
                ),
              ),
              const SizedBox(height: SK.s3),
              PhoneOtpPanel(
                askPhone: askPhone,
                requestCode: requestCode,
                verifyCode: verifyCode,
                submitLabel: submitLabel,
                hint: hint,
                initialPhone: initialPhone,
                onDone: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
