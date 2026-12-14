import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/data/secret_screen.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../../domain/account_security.dart';
import '../controllers/otp_flow_controller.dart';
import '../security_deps.dart';
import '../security_texts.dart';
import '../widgets/otp_code_step.dart';
import '../widgets/password_reauth_sheet.dart';
import '../widgets/security_widgets.dart';

/// Backup (recovery) codes: rotation = password proof + OTP, plaintext shown
/// ONCE on a protected screen and kept nowhere. Offered only when the server
/// reports the capability.
class RecoveryCodesPage extends StatefulWidget {
  const RecoveryCodesPage({super.key, required this.deps, this.info});
  final SecurityDeps deps;
  final RecoveryCodesInfo? info;

  @override
  State<RecoveryCodesPage> createState() => _RecoveryCodesPageState();
}

class _RecoveryCodesPageState extends State<RecoveryCodesPage> {
  OtpFlowController<RecoveryCodesBatch>? _flow;
  RecoveryCodesBatch? _shown;

  @override
  void dispose() {
    _shown = null; // plaintext leaves memory with the screen
    _flow?.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final deps = widget.deps;
    final locale = AppL10n.of(context).t('ru', 'kk');
    final proof = await showPasswordReauthSheet(
      context,
      repository: deps.security,
      purpose: ReauthPurpose.recoveryCodeEnroll,
      now: deps.now,
    );
    if (proof == null || !mounted) return;
    final flow =
        OtpFlowController<RecoveryCodesBatch>(
          now: deps.now,
          request: () => deps.security.requestRecoveryCodesRotation(
            locale: locale,
            proof: proof,
          ),
          complete: (id, code) => deps.security.completeRecoveryCodesRotation(
            challengeId: id,
            code: code,
            proof: proof,
          ),
        )..addListener(() {
          if (mounted) setState(() {});
        });
    setState(() {
      _flow?.dispose();
      _flow = flow;
    });
    flow.requestCode();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final shown = _shown;
    if (shown != null) {
      return _CodesShown(
        batch: shown,
        secretScreen: widget.deps.secretScreen,
        onDone: () {
          setState(() => _shown = null);
          Navigator.of(context).pop(true);
        },
      );
    }
    final flow = _flow;
    final info = widget.info;
    return PhoneV2Scaffold(
      title: l.t('Резервные коды', 'Резервтік кодтар'),
      subtitle: l.t(
        'Резервные коды помогают подтвердить, что это ваш аккаунт, если вы потеряете доступ. Новый набор делает прежний недействительным. Мы покажем коды один раз и не сохраняем их.',
        'Резервтік кодтар қолжетімділікті жоғалтсаңыз, бұл сіздің аккаунтыңыз екенін растауға көмектеседі. Жаңа жинақ алдыңғысын жарамсыз етеді. Кодтарды бір рет көрсетеміз және сақтамаймыз.',
      ),
      onBack: () => Navigator.of(context).pop(),
      children: [
        if (info != null)
          SecurityNote(
            info.remainingCount <= 2
                ? l.t(
                    'Осталось кодов: ${info.remainingCount}. Лучше выпустить новый набор.',
                    'Қалған кодтар: ${info.remainingCount}. Жаңа жинақ шығарған дұрыс.',
                  )
                : l.t(
                    'Осталось кодов: ${info.remainingCount}.',
                    'Қалған кодтар: ${info.remainingCount}.',
                  ),
          ),
        if (flow == null)
          PhoneV2PrimaryButton(
            key: const ValueKey('codes-start'),
            label: l.t('Выпустить новый набор', 'Жаңа жинақ шығару'),
            onPressed: _begin,
          )
        else ...[
          OtpCodeStep<RecoveryCodesBatch>(
            controller: flow,
            requestLabel: l.t('Получить код', 'Кодты алу'),
            submitLabel: l.t('Показать коды', 'Кодтарды көрсету'),
            onDone: (batch) => setState(() => _shown = batch),
          ),
          if (flow.outcomeUnknown) ...[
            const SizedBox(height: SK.s3),
            PhoneV2ErrorText(rotationLostText(l)),
          ],
        ],
      ],
    );
  }
}

class _CodesShown extends StatefulWidget {
  const _CodesShown({
    required this.batch,
    required this.secretScreen,
    required this.onDone,
  });

  final RecoveryCodesBatch batch;
  final SecretScreen secretScreen;
  final VoidCallback onDone;

  @override
  State<_CodesShown> createState() => _CodesShownState();
}

class _CodesShownState extends State<_CodesShown> {
  bool _saved = false;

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
      canPop: false,
      child: PhoneV2Scaffold(
        title: l.t('Ваши резервные коды', 'Сіздің резервтік кодтарыңыз'),
        subtitle: l.t(
          'Мы показываем их только сейчас. Запишите на бумаге или сохраните в менеджере паролей.',
          'Оларды тек қазір көрсетеміз. Қағазға жазыңыз немесе құпиясөз менеджеріне сақтаңыз.',
        ),
        children: [
          Container(
            key: const ValueKey('codes-card'),
            padding: const EdgeInsets.all(SK.s4),
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(SKRadius.md),
              border: Border.all(color: c.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final code in widget.batch.codes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      code,
                      style: SKTextStyles.mono.copyWith(
                        fontSize: 18,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: SK.s3),
          PhoneV2PrimaryButton(
            key: const ValueKey('codes-copy'),
            variant: BBButtonVariant.outline,
            label: l.t('Скопировать', 'Көшіру'),
            onPressed: () => widget.secretScreen.copySensitive(
              widget.batch.codes.join('\n'),
            ),
          ),
          CheckboxListTile(
            key: const ValueKey('codes-saved'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _saved,
            onChanged: (v) => setState(() => _saved = v ?? false),
            title: Text(l.t('Я сохранил(а) коды', 'Мен кодтарды сақтадым')),
          ),
          PhoneV2PrimaryButton(
            key: const ValueKey('codes-done'),
            label: l.t('Готово', 'Дайын'),
            onPressed: _saved ? widget.onDone : null,
          ),
        ],
      ),
    );
  }
}
