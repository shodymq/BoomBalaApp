import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/domain/kz_phone.dart';
import '../../../auth/domain/mobile_auth_session.dart';
import '../../../auth/domain/password_rules.dart';
import '../../../auth/domain/phone_mask.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/otp_flow_controller.dart';
import '../security_deps.dart';
import '../security_texts.dart';
import '../widgets/otp_code_step.dart';

/// Password recovery for signed-out users: request -> 6-digit code -> an
/// independent proof of the SAME account ({clerk | recovery_code}) -> new
/// password -> signed in. Reached only when the server says
/// `phoneV2.recoveryEnabled` and lists an OTP transport; otherwise the gateway
/// keeps its honest "unavailable" dialog. A request is sent only by the
/// button, never automatically.
class PasswordRecoveryPage extends StatefulWidget {
  const PasswordRecoveryPage({
    super.key,
    required this.deps,
    this.initialPhone = '',
  });

  final SecurityDeps deps;
  final String initialPhone;

  @override
  State<PasswordRecoveryPage> createState() => _PasswordRecoveryPageState();
}

class _PasswordRecoveryPageState extends State<PasswordRecoveryPage> {
  late final TextEditingController _phone;
  final _recoveryCode = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  OtpFlowController<MobileAuthSession>? _flow;
  String? _clerkToken;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    _phone = TextEditingController(
      text: KzPhoneMaskFormatter.format(widget.initialPhone),
    );
  }

  @override
  void dispose() {
    _flow?.dispose();
    _phone.dispose();
    _recoveryCode.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _begin() {
    final normalized = normalizeKzMobile(_phone.text);
    if (normalized == null) {
      setState(() => _inputError = 'validation_error');
      return;
    }
    final deps = widget.deps;
    final locale = AppL10n.of(context).t('ru', 'kk');
    _flow?.dispose();
    final flow =
        OtpFlowController<MobileAuthSession>(
          now: deps.now,
          request: () =>
              deps.otp.requestRecovery(phone: normalized, locale: locale),
          complete: (id, code) {
            if (PasswordRules.validate(
                      _password.text,
                      deps.config.passwordPolicy,
                    ) !=
                    null ||
                _password.text != _repeat.text) {
              throw const AccountSecurityException('validation_error');
            }
            final RecoveryProof proof;
            final token = _clerkToken;
            final recoveryCode = _recoveryCode.text.trim();
            if (token != null && token.isNotEmpty) {
              proof = RecoveryProof.clerk(token);
            } else if (recoveryCode.isNotEmpty) {
              proof = RecoveryProof.recoveryCode(recoveryCode);
            } else {
              throw const AccountSecurityException(
                'independent_recovery_required',
              );
            }
            return deps.otp.completeRecovery(
              challengeId: id,
              code: code,
              newPassword: _password.text,
              recoveryProof: proof,
            );
          },
        )..addListener(() {
          if (mounted) setState(() {});
        });
    setState(() {
      _inputError = null;
      _flow = flow;
    });
    flow.requestCode();
  }

  Future<void> _useClerk() async {
    final steps = widget.deps.clerkStepUps;
    if (steps.isEmpty) return;
    final token = await steps.first.request(context);
    if (mounted && token.isNotEmpty) setState(() => _clerkToken = token);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final flow = _flow;
    final waiting =
        flow != null &&
        (flow.status == OtpFlowStatus.awaitingCode ||
            flow.status == OtpFlowStatus.verifying);
    return PhoneV2Scaffold(
      title: l.t('Восстановление пароля', 'Құпиясөзді қалпына келтіру'),
      subtitle: waiting
          ? l.t(
              'Если для этого номера возможно восстановление, мы отправили код. Введите код, подтвердите, что это ваш аккаунт, и задайте новый пароль.',
              'Бұл нөмір үшін қалпына келтіру мүмкін болса, код жібердік. Кодты енгізіңіз, бұл сіздің аккаунтыңыз екенін растаңыз және жаңа құпиясөз қойыңыз.',
            )
          : l.t(
              'Введите номер. Код отправляется только после нажатия кнопки.',
              'Нөмірді енгізіңіз. Код тек түймені басқаннан кейін жіберіледі.',
            ),
      onBack: () => Navigator.of(context).pop(),
      children: [
        if (!waiting) ...[
          AppTextField(
            key: const ValueKey('recovery-phone'),
            controller: _phone,
            label: l.t('Номер телефона', 'Телефон нөмірі'),
            keyboardType: TextInputType.phone,
            inputFormatters: const [KzPhoneMaskFormatter()],
            errorText: _inputError == null
                ? null
                : securityErrorText(l, _inputError!),
          ),
          const SizedBox(height: SK.s4),
        ] else ...[
          AppTextField(
            key: const ValueKey('recovery-backup-code'),
            controller: _recoveryCode,
            label: l.t('Резервный код', 'Резервтік код'),
            autocorrect: false,
            enableSuggestions: false,
          ),
          if (widget.deps.clerkStepUps.isNotEmpty)
            PhoneV2LinkButton(
              key: const ValueKey('recovery-use-clerk'),
              label: _clerkToken == null
                  ? l.t('Подтвердить через Google', 'Google арқылы растау')
                  : l.t('Google подтверждён', 'Google расталды'),
              onPressed: _useClerk,
            ),
          const SizedBox(height: SK.s3),
          AppTextField(
            key: const ValueKey('recovery-new-password'),
            controller: _password,
            label: l.t('Новый пароль', 'Жаңа құпиясөз'),
            obscure: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: SK.s3),
          AppTextField(
            key: const ValueKey('recovery-repeat-password'),
            controller: _repeat,
            label: l.t('Повторите пароль', 'Құпиясөзді қайталаңыз'),
            obscure: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: SK.s4),
        ],
        if (flow == null)
          PhoneV2PrimaryButton(
            key: const ValueKey('recovery-send'),
            label: l.t('Получить код', 'Кодты алу'),
            onPressed: _begin,
          )
        else
          OtpCodeStep<MobileAuthSession>(
            controller: flow,
            requestLabel: l.t('Получить код', 'Кодты алу'),
            submitLabel: l.t(
              'Сменить пароль и войти',
              'Құпиясөзді өзгертіп кіру',
            ),
            onDone: (session) {
              widget.deps.auth.adoptSignedInSession(session);
              Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
      ],
    );
  }
}
