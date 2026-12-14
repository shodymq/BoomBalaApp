import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/app_text_field.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../controllers/otp_flow_controller.dart';
import '../security_texts.dart';

/// Reusable "enter the 6-digit code" block bound to an [OtpFlowController].
/// Sends nothing by itself: the request is an explicit button, the resend
/// countdown is the server's.
class OtpCodeStep<T> extends StatefulWidget {
  const OtpCodeStep({
    super.key,
    required this.controller,
    required this.requestLabel,
    required this.submitLabel,
    this.onDone,
  });

  final OtpFlowController<T> controller;
  final String requestLabel;
  final String submitLabel;
  final void Function(T result)? onDone;

  @override
  State<OtpCodeStep<T>> createState() => _OtpCodeStepState<T>();
}

class _OtpCodeStepState<T> extends State<OtpCodeStep<T>> {
  final _code = TextEditingController();
  Timer? _ticker;

  OtpFlowController<T> get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onChange);
  }

  void _onChange() {
    if (!mounted) return;
    _ticker?.cancel();
    if (_c.secondsUntilResend > 0) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted || _c.secondsUntilResend == 0) t.cancel();
        if (mounted) setState(() {});
      });
    }
    setState(() {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _c.removeListener(_onChange);
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // The page may swap this widget out as soon as the flow is done, so the
    // callback is captured first and still delivered.
    final onDone = widget.onDone;
    final ok = await _c.submitCode(_code.text);
    if (!ok) return;
    if (mounted) _code.clear();
    onDone?.call(_c.result as T);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    final waiting =
        _c.status == OtpFlowStatus.awaitingCode ||
        _c.status == OtpFlowStatus.verifying;
    final error = _c.error;
    final left = _c.secondsUntilResend;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!waiting)
          PhoneV2PrimaryButton(
            key: const ValueKey('otp-request'),
            label: widget.requestLabel,
            busy: _c.status == OtpFlowStatus.requesting,
            onPressed: _c.canRequest ? _c.requestCode : null,
          ),
        if (waiting) ...[
          AppTextField(
            key: const ValueKey('otp-code'),
            controller: _code,
            label: l.t('Код из сообщения', 'Хабарламадағы код'),
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[0-9]')),
              LengthLimitingTextInputFormatter(6),
            ],
          ),
          const SizedBox(height: SK.s4),
          PhoneV2PrimaryButton(
            key: const ValueKey('otp-submit'),
            label: widget.submitLabel,
            busy: _c.status == OtpFlowStatus.verifying,
            onPressed: _submit,
          ),
          const SizedBox(height: SK.s2),
          PhoneV2LinkButton(
            key: const ValueKey('otp-resend'),
            label: left > 0
                ? l.t(
                    'Отправить снова через $left с',
                    '$left с кейін қайта жіберу',
                  )
                : l.t('Отправить код снова', 'Кодты қайта жіберу'),
            onPressed: _c.canRequest ? _c.requestCode : null,
          ),
        ],
        if (error != null) ...[
          const SizedBox(height: SK.s3),
          PhoneV2ErrorText(securityErrorText(l, error.code, secondsLeft: left)),
          if (_c.outcomeUnknown)
            Padding(
              padding: const EdgeInsets.only(top: SK.s2),
              child: Text(
                l.t(
                  'Мы не повторяем действие автоматически.',
                  'Әрекетті автоматты түрде қайталамаймыз.',
                ),
                style: SKTextStyles.small.copyWith(color: c.textSecondary),
              ),
            ),
        ],
      ],
    );
  }
}
