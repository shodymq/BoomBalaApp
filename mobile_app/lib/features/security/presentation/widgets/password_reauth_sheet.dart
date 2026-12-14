import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/password_reauth_controller.dart';
import '../security_texts.dart';

/// The ONE password re-confirmation sheet used by every sensitive action
/// (deletion, phone change, link, backup codes, sign-out others, key reissue).
/// Returns a one-time [ReauthProof], or null when cancelled.
Future<ReauthProof?> showPasswordReauthSheet(
  BuildContext context, {
  required AccountSecurityRepository repository,
  required ReauthPurpose purpose,
  String? title,
  String? explanation,
  DateTime Function()? now,
}) {
  return showModalBottomSheet<ReauthProof>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => PasswordReauthSheet(
      controller: PasswordReauthController(
        repository: repository,
        purpose: purpose,
        now: now,
      ),
      title: title,
      explanation: explanation,
    ),
  );
}

class PasswordReauthSheet extends StatefulWidget {
  const PasswordReauthSheet({
    super.key,
    required this.controller,
    this.title,
    this.explanation,
  });

  final PasswordReauthController controller;
  final String? title;
  final String? explanation;

  @override
  State<PasswordReauthSheet> createState() => _PasswordReauthSheetState();
}

class _PasswordReauthSheetState extends State<PasswordReauthSheet> {
  final _password = TextEditingController();
  bool _visible = false;
  Timer? _ticker;

  PasswordReauthController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
  }

  void _onChange() {
    if (!mounted) return;
    _ticker?.cancel();
    if (_c.blocked) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || !_c.blocked) t.cancel();
        if (mounted) setState(() {});
      });
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _c.removeListener(_onChange);
    _c.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final proof = await _c.submit(_password.text);
    if (proof != null && mounted) {
      _password.clear();
      Navigator.of(context).pop(proof);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final colors = SKTheme.of(context).colors;
    final error = _c.errorCode;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        SK.s5,
        SK.s2,
        SK.s5,
        MediaQuery.of(context).viewInsets.bottom + SK.s5,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title ?? l.t('Подтвердите пароль', 'Құпиясөзді растаңыз'),
              style: SKTextStyles.h2.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: SK.s2),
            Text(
              widget.explanation ??
                  l.t(
                    'Введите пароль, чтобы подтвердить, что это вы.',
                    'Бұл сіз екеніңізді растау үшін құпиясөзді енгізіңіз.',
                  ),
              style: SKTextStyles.body.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: SK.s4),
            AppTextField(
              key: const ValueKey('reauth-password'),
              controller: _password,
              label: l.t('Пароль', 'Құпиясөз'),
              obscure: !_visible,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              suffix: IconButton(
                key: const ValueKey('reauth-toggle'),
                tooltip: _visible
                    ? l.t('Скрыть пароль', 'Құпиясөзді жасыру')
                    : l.t('Показать пароль', 'Құпиясөзді көрсету'),
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: () => setState(() => _visible = !_visible),
                icon: Icon(
                  _visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: SK.s3),
              PhoneV2ErrorText(
                securityErrorText(l, error, secondsLeft: _c.secondsLeft),
              ),
            ],
            const SizedBox(height: SK.s4),
            PhoneV2PrimaryButton(
              key: const ValueKey('reauth-submit'),
              label: l.t('Подтвердить', 'Растау'),
              busy: _c.busy,
              onPressed: _c.blocked ? null : _submit,
            ),
            PhoneV2LinkButton(
              key: const ValueKey('reauth-cancel'),
              label: l.t('Отмена', 'Бас тарту'),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
