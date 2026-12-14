import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/domain/kz_phone.dart';
import '../../../auth/domain/phone_mask.dart';
import '../../../auth/domain/sign_in_methods.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/otp_flow_controller.dart';
import '../security_deps.dart';
import '../security_texts.dart';
import '../widgets/otp_code_step.dart';
import '../widgets/password_reauth_sheet.dart';

/// Change the verified number: password proof of the CURRENT account, then an
/// OTP to the NEW number (not the old one).
class PhoneChangePage extends StatefulWidget {
  const PhoneChangePage({super.key, required this.deps});
  final SecurityDeps deps;

  @override
  State<PhoneChangePage> createState() => _PhoneChangePageState();
}

class _PhoneChangePageState extends State<PhoneChangePage> {
  final _phone = TextEditingController();
  OtpFlowController<SignInMethods>? _flow;
  ReauthProof? _proof;
  String? _error;

  @override
  void dispose() {
    _flow?.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final deps = widget.deps;
    final normalized = normalizeKzMobile(_phone.text);
    if (normalized == null) {
      setState(() => _error = 'validation_error');
      return;
    }
    final locale = AppL10n.of(context).t('ru', 'kk');
    final proof = await showPasswordReauthSheet(
      context,
      repository: deps.security,
      purpose: ReauthPurpose.phoneChange,
      now: deps.now,
    );
    if (proof == null || !mounted) return;
    _proof = proof;
    final flow =
        OtpFlowController<SignInMethods>(
          now: deps.now,
          request: () => deps.security.requestPhoneChange(
            newPhone: normalized,
            locale: locale,
            proof: proof,
          ),
          complete: (id, code) => deps.security.completePhoneChange(
            phone: normalized,
            challengeId: id,
            code: code,
            proof: proof,
          ),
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
    if (flow?.status == OtpFlowStatus.done) {
      return PhoneV2Scaffold(
        title: l.t('Номер изменён', 'Нөмір өзгертілді'),
        children: [
          PhoneV2PrimaryButton(
            key: const ValueKey('phonechange-done'),
            label: l.t('Готово', 'Дайын'),
            onPressed: () {
              widget.deps.auth.reconcileSession();
              Navigator.of(context).pop(true);
            },
          ),
        ],
      );
    }
    return PhoneV2Scaffold(
      title: l.t('Изменить номер', 'Нөмірді өзгерту'),
      subtitle: l.t(
        'Введите новый номер. Мы попросим пароль, а код придёт на НОВЫЙ номер.',
        'Жаңа нөмірді енгізіңіз. Құпиясөз сұраймыз, ал код ЖАҢА нөмірге келеді.',
      ),
      onBack: () => Navigator.of(context).pop(),
      children: [
        AppTextField(
          key: const ValueKey('phonechange-phone'),
          controller: _phone,
          label: l.t('Новый номер', 'Жаңа нөмір'),
          keyboardType: TextInputType.phone,
          inputFormatters: const [KzPhoneMaskFormatter()],
          errorText: _error == null ? null : securityErrorText(l, _error!),
        ),
        const SizedBox(height: SK.s4),
        if (flow == null)
          PhoneV2PrimaryButton(
            key: const ValueKey('phonechange-start'),
            label: l.t('Продолжить', 'Жалғастыру'),
            onPressed: _begin,
          )
        else
          OtpCodeStep<SignInMethods>(
            controller: flow,
            requestLabel: l.t('Получить код', 'Кодты алу'),
            submitLabel: l.t('Изменить номер', 'Нөмірді өзгерту'),
          ),
        if (_proof != null && flow?.error?.code == 'invalid_or_expired_proof')
          PhoneV2LinkButton(
            key: const ValueKey('phonechange-restart'),
            label: l.t('Начать заново', 'Қайта бастау'),
            onPressed: () => setState(() {
              _flow?.dispose();
              _flow = null;
              _proof = null;
            }),
          ),
      ],
    );
  }
}
