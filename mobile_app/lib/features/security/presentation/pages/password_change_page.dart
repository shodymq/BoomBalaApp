import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/domain/password_rules.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/password_change_controller.dart';
import '../widgets/password_reauth_sheet.dart';
import '../security_deps.dart';
import '../security_texts.dart';

/// Password change (PROPOSED endpoint, shown only when the server reports the
/// `changePassword` capability).
class PasswordChangePage extends StatefulWidget {
  const PasswordChangePage({super.key, required this.deps});
  final SecurityDeps deps;

  @override
  State<PasswordChangePage> createState() => _PasswordChangePageState();
}

class _PasswordChangePageState extends State<PasswordChangePage> {
  late final PasswordChangeController _c;
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  bool _visible = false;
  bool _touched = false;

  @override
  void initState() {
    super.initState();
    _c =
        PasswordChangeController(
          repository: widget.deps.security,
          policy: widget.deps.config.passwordPolicy,
          onBundle: (r) => widget.deps.auth.applyBundleResult(r),
          onOutcomeUnknown: () =>
              widget.deps.auth.reconcileAfterPasswordChange(),
        )..addListener(() {
          if (mounted) setState(() {});
        });
  }

  @override
  void dispose() {
    _c.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  String? _newPasswordError(AppL10n l) {
    if (!_touched) return null;
    final policy = widget.deps.config.passwordPolicy;
    switch (_c.validateNew(_next.text)) {
      case PasswordProblem.tooShort:
        return l.t(
          'Минимум ${policy.minLength} символов.',
          'Кемінде ${policy.minLength} таңба.',
        );
      case PasswordProblem.tooLong:
        return l.t(
          'Не больше ${policy.maxLength} символов.',
          '${policy.maxLength} таңбадан аспауы керек.',
        );
      case null:
        return null;
    }
  }

  Future<void> _submit() async {
    setState(() => _touched = true);
    if (_c.validateNew(_next.text) != null || _repeat.text != _next.text) {
      return;
    }
    final l = AppL10n.of(context);
    final proof = await showPasswordReauthSheet(
      context,
      repository: widget.deps.security,
      purpose: ReauthPurpose.passwordChange,
      now: widget.deps.now,
      title: l.t('Подтвердите текущий пароль', 'Ағымдағы құпиясөзді растаңыз'),
      explanation: l.t(
        'Введите текущий пароль. Это не восстановление забытого пароля.',
        'Ағымдағы құпиясөзді енгізіңіз. Бұл ұмытқан құпиясөзді қалпына келтіру емес.',
      ),
    );
    if (proof == null || !mounted) return;
    await _c.submit(proof: proof, newPassword: _next.text);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final mismatch = _touched && _repeat.text != _next.text;
    if (_c.done) {
      return PhoneV2Scaffold(
        title: l.t('Пароль изменён', 'Құпиясөз өзгертілді'),
        subtitle: l.t(
          'Новый пароль уже действует.',
          'Жаңа құпиясөз қолданылып жатыр.',
        ),
        children: [
          PhoneV2PrimaryButton(
            key: const ValueKey('pwchange-done'),
            label: l.t('Готово', 'Дайын'),
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      );
    }
    return PhoneV2Scaffold(
      title: l.t('Смена пароля', 'Құпиясөзді өзгерту'),
      onBack: () => Navigator.of(context).pop(),
      children: [
        AppTextField(
          key: const ValueKey('pwchange-new'),
          controller: _next,
          label: l.t('Новый пароль', 'Жаңа құпиясөз'),
          obscure: !_visible,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.newPassword],
          errorText: _newPasswordError(l),
          onChanged: (_) => setState(() => _touched = true),
        ),
        const SizedBox(height: SK.s3),
        AppTextField(
          key: const ValueKey('pwchange-repeat'),
          controller: _repeat,
          label: l.t('Повторите новый пароль', 'Жаңа құпиясөзді қайталаңыз'),
          obscure: !_visible,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          errorText: mismatch
              ? l.t('Пароли не совпадают.', 'Құпиясөздер сәйкес емес.')
              : null,
          onChanged: (_) => setState(() => _touched = true),
        ),
        PhoneV2LinkButton(
          key: const ValueKey('pwchange-toggle'),
          label: _visible
              ? l.t('Скрыть пароли', 'Құпиясөздерді жасыру')
              : l.t('Показать пароли', 'Құпиясөздерді көрсету'),
          onPressed: () => setState(() => _visible = !_visible),
        ),
        if (_c.errorCode != null) ...[
          PhoneV2ErrorText(securityErrorText(l, _c.errorCode!)),
          const SizedBox(height: SK.s3),
        ],
        PhoneV2PrimaryButton(
          key: const ValueKey('pwchange-submit'),
          label: l.t('Сменить пароль', 'Құпиясөзді өзгерту'),
          busy: _c.busy,
          onPressed: mismatch ? null : _submit,
        ),
      ],
    );
  }
}
