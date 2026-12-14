import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/domain/auth_state.dart';
import '../../../auth/domain/mobile_auth_session.dart';
import '../../../auth/domain/password_rules.dart';
import '../../../auth/domain/kz_phone.dart';
import '../../../auth/domain/phone_mask.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/otp_flow_controller.dart';
import '../security_deps.dart';
import '../security_texts.dart';
import '../widgets/otp_code_step.dart';
import '../widgets/password_reauth_sheet.dart';
import '../widgets/security_widgets.dart';

String _localeOf(BuildContext context) => AppL10n.of(context).t('ru', 'kk');

/// Confirms ownership of a number for the CURRENT account. Reached only from
/// the Security Center and only when `phoneV2.verificationEnabled`; never on
/// app start, never blocking.
class PhoneVerificationPage extends StatefulWidget {
  const PhoneVerificationPage({super.key, required this.deps});
  final SecurityDeps deps;

  @override
  State<PhoneVerificationPage> createState() => _PhoneVerificationPageState();
}

class _PhoneVerificationPageState extends State<PhoneVerificationPage> {
  final _phone = TextEditingController();
  OtpFlowController<AuthState>? _flow;
  String? _normalized;
  String? _inputError;

  @override
  void dispose() {
    _flow?.dispose();
    _phone.dispose();
    super.dispose();
  }

  void _begin() {
    final normalized = normalizeKzMobile(_phone.text);
    if (normalized == null) {
      setState(() => _inputError = 'validation_error');
      return;
    }
    final locale = _localeOf(context);
    _flow?.dispose();
    final flow =
        OtpFlowController<AuthState>(
          now: widget.deps.now,
          request: () => widget.deps.otp.requestVerification(
            phone: normalized,
            locale: locale,
          ),
          complete: (id, code) =>
              widget.deps.otp.completeVerification(challengeId: id, code: code),
        )..addListener(() {
          if (mounted) setState(() {});
        });
    setState(() {
      _normalized = normalized;
      _inputError = null;
      _flow = flow;
    });
    flow.requestCode();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final flow = _flow;
    if (flow?.status == OtpFlowStatus.done) {
      return PhoneV2Scaffold(
        title: l.t('Номер подтверждён', 'Нөмір расталды'),
        children: [
          PhoneV2PrimaryButton(
            key: const ValueKey('verify-done'),
            label: l.t('Готово', 'Дайын'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
    }
    if (flow?.error?.code == 'phone_claim_required') {
      return PhoneClaimExplanationPage(
        deps: widget.deps,
        phone: _normalized!,
        onBack: () => setState(() => _flow = null),
      );
    }
    return PhoneV2Scaffold(
      title: l.t('Подтвердить номер', 'Нөмірді растау'),
      subtitle: l.t(
        'Мы отправим код по SMS или в WhatsApp, только когда вы нажмёте кнопку. Подтверждённый номер помогает вернуть доступ к аккаунту.',
        'Код SMS немесе WhatsApp арқылы тек сіз түймені басқанда жіберіледі. Расталған нөмір аккаунтқа қолжетімділікті қайтаруға көмектеседі.',
      ),
      onBack: () => Navigator.of(context).pop(),
      children: [
        AppTextField(
          key: const ValueKey('verify-phone'),
          controller: _phone,
          label: l.t('Номер телефона', 'Телефон нөмірі'),
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          inputFormatters: const [KzPhoneMaskFormatter()],
          errorText: _inputError == null
              ? null
              : securityErrorText(l, _inputError!),
        ),
        const SizedBox(height: SK.s4),
        if (flow == null)
          PhoneV2PrimaryButton(
            key: const ValueKey('verify-send'),
            label: l.t('Получить код', 'Кодты алу'),
            onPressed: _begin,
          )
        else
          OtpCodeStep<AuthState>(
            controller: flow,
            requestLabel: l.t('Получить код', 'Кодты алу'),
            submitLabel: l.t('Подтвердить', 'Растау'),
            onDone: (state) => widget.deps.auth.applyAuthState(state),
          ),
      ],
    );
  }
}

/// Honest explanation shown when the number already belongs to another
/// account: nothing is merged and no data moves.
class PhoneClaimExplanationPage extends StatelessWidget {
  const PhoneClaimExplanationPage({
    super.key,
    required this.deps,
    required this.phone,
    required this.onBack,
  });

  final SecurityDeps deps;
  final String phone;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return PhoneV2Scaffold(
      title: l.t('Этот номер уже занят', 'Бұл нөмір бос емес'),
      subtitle: l.t(
        'Аккаунты не объединяются, данные не переносятся. Если номер ваш, вы можете подтвердить право на него — выберите вариант.',
        'Аккаунттар біріктірілмейді, деректер көшірілмейді. Нөмір сіздікі болса, оған құқығыңызды растай аласыз — нұсқаны таңдаңыз.',
      ),
      onBack: onBack,
      children: [
        PhoneV2PrimaryButton(
          key: const ValueKey('claim-attach'),
          label: l.t('Привязать к этому аккаунту', 'Осы аккаунтқа байлау'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<bool>(
              builder: (_) => PhoneClaimPage(
                deps: deps,
                phone: phone,
                mode: PhoneClaimMode.attach,
              ),
            ),
          ),
        ),
        const SizedBox(height: SK.s3),
        PhoneV2PrimaryButton(
          key: const ValueKey('claim-create'),
          variant: BBButtonVariant.outline,
          label: l.t(
            'Создать новый аккаунт на номер',
            'Нөмірге жаңа аккаунт ашу',
          ),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<bool>(
              builder: (_) => PhoneClaimPage(
                deps: deps,
                phone: phone,
                mode: PhoneClaimMode.create,
              ),
            ),
          ),
        ),
        const SizedBox(height: SK.s3),
        SecurityNote(
          l.t(
            'Новый аккаунт будет пустым: билеты и данные текущего аккаунта в него не переносятся.',
            'Жаңа аккаунт бос болады: ағымдағы аккаунттың билеттері мен деректері оған көшірілмейді.',
          ),
          key: const ValueKey('claim-create-note'),
        ),
      ],
    );
  }
}

enum PhoneClaimMode { attach, create }

class PhoneClaimPage extends StatefulWidget {
  const PhoneClaimPage({
    super.key,
    required this.deps,
    required this.phone,
    required this.mode,
  });

  final SecurityDeps deps;
  final String phone;
  final PhoneClaimMode mode;

  @override
  State<PhoneClaimPage> createState() => _PhoneClaimPageState();
}

class _PhoneClaimPageState extends State<PhoneClaimPage> {
  OtpFlowController<Object>? _flow;
  ReauthProof? _proof;
  final _password = TextEditingController();
  bool _consent = false;
  String? _error;

  @override
  void dispose() {
    _flow?.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final deps = widget.deps;
    final locale = _localeOf(context);
    if (widget.mode == PhoneClaimMode.attach) {
      final proof = await showPasswordReauthSheet(
        context,
        repository: deps.security,
        purpose: ReauthPurpose.phoneChange,
        now: deps.now,
      );
      if (proof == null || !mounted) return;
      _proof = proof;
    } else {
      if (PasswordRules.validate(_password.text, deps.config.passwordPolicy) !=
              null ||
          !_consent) {
        setState(() => _error = 'validation_error');
        return;
      }
    }
    final flow =
        OtpFlowController<Object>(
          now: deps.now,
          request: () =>
              deps.otp.requestClaim(phone: widget.phone, locale: locale),
          complete: (id, code) async {
            if (widget.mode == PhoneClaimMode.attach) {
              return deps.otp.completeClaimAttach(
                challengeId: id,
                code: code,
                proof: _proof!,
              );
            }
            return deps.otp.completeClaimCreate(
              challengeId: id,
              code: code,
              newPassword: _password.text,
              consentVersion: deps.consentVersion,
            );
          },
        )..addListener(() {
          if (mounted) setState(() {});
        });
    setState(() {
      _error = null;
      _flow?.dispose();
      _flow = flow;
    });
    flow.requestCode();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final flow = _flow;
    final create = widget.mode == PhoneClaimMode.create;
    return PhoneV2Scaffold(
      title: create
          ? l.t('Новый аккаунт на номер', 'Нөмірге жаңа аккаунт')
          : l.t('Привязать номер', 'Нөмірді байлау'),
      onBack: () => Navigator.of(context).pop(),
      children: [
        if (create && flow == null) ...[
          AppTextField(
            key: const ValueKey('claim-password'),
            controller: _password,
            label: l.t('Новый пароль', 'Жаңа құпиясөз'),
            obscure: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          CheckboxListTile(
            key: const ValueKey('claim-consent'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _consent,
            onChanged: (v) => setState(() => _consent = v ?? false),
            title: Text(
              l.t(
                'Принимаю условия и политику конфиденциальности',
                'Шарттар мен құпиялылық саясатын қабылдаймын',
              ),
            ),
          ),
        ],
        if (_error != null) ...[
          PhoneV2ErrorText(securityErrorText(l, _error!)),
          const SizedBox(height: SK.s3),
        ],
        if (flow == null)
          PhoneV2PrimaryButton(
            key: const ValueKey('claim-start'),
            label: l.t('Получить код', 'Кодты алу'),
            onPressed: _begin,
          )
        else
          OtpCodeStep<Object>(
            controller: flow,
            requestLabel: l.t('Получить код', 'Кодты алу'),
            submitLabel: l.t('Подтвердить', 'Растау'),
            onDone: (result) async {
              if (result is AuthState) {
                widget.deps.auth.applyAuthState(result);
              } else {
                widget.deps.auth.adoptSignedInSession(
                  result as MobileAuthSession,
                );
              }
              if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            },
          ),
      ],
    );
  }
}
