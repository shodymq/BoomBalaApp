import 'package:flutter/material.dart';

import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/primary_button.dart';

/// Shared chrome for every Auth V2 step: back arrow, title, scrolling body.
/// Scrolls and wraps, so 320dp wide + 1.5x text still fits.
class PhoneV2Scaffold extends StatelessWidget {
  const PhoneV2Scaffold({
    super.key,
    required this.title,
    required this.children,
    this.onBack,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(SK.s5, SK.s3, SK.s5, SK.s6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onBack != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    key: const ValueKey('v2-back'),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: onBack,
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                )
              else
                const SizedBox(height: SK.s3),
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: SKTextStyles.h1.copyWith(color: c.textPrimary),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: SK.s2),
                Text(
                  subtitle!,
                  style: SKTextStyles.body.copyWith(color: c.textSecondary),
                ),
              ],
              const SizedBox(height: SK.s5),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// Text-style action with a 48dp touch target.
class PhoneV2LinkButton extends StatelessWidget {
  const PhoneV2LinkButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: c.cta,
        alignment: Alignment.centerLeft,
      ),
      child: Text(
        label,
        style: SKTextStyles.body.copyWith(
          color: onPressed == null ? c.textDisabled : c.cta,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class PhoneV2ErrorText extends StatelessWidget {
  const PhoneV2ErrorText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.error_outline_rounded, size: 18, color: c.danger),
          ),
          const SizedBox(width: SK.s2),
          Expanded(
            child: Text(
              text,
              key: const ValueKey('v2-error'),
              style: SKTextStyles.body.copyWith(color: c.danger),
            ),
          ),
        ],
      ),
    );
  }
}

/// Primary action: disabled while [onPressed] is null, spinner while [busy].
class PhoneV2PrimaryButton extends StatelessWidget {
  const PhoneV2PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.variant = BBButtonVariant.primary,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final BBButtonVariant variant;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        BBPillButton(
          label: label,
          variant: variant,
          onPressed: busy ? null : onPressed,
        ),
        if (busy)
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
      ],
    );
  }
}
