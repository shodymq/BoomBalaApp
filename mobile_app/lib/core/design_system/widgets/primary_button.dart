// Boom Bala pill buttons (boombala.kz): violet primary, yellow accent, outline.
// Hard bottom edge collapses on press. Disabled: flat muted pill, no edge.
// DestructiveButton: danger-soft background, for destructive actions.

import 'package:flutter/material.dart';

import '../motion/bb_motion.dart';
import '../sk_color_scheme.dart';
import '../sk_design_tokens.dart';
import '../sk_theme.dart';

enum SKButtonSize { sm, md, lg }

/// Site button variants (boombala.kz `buttonStyles.ts`).
enum BBButtonVariant { primary, accent, outline }

/// Pill with a hard bottom edge. Press moves the face down 3px, collapsing the
/// edge from 5px to 2px, exactly like the site (`active:translate-y-[3px]`).
class BBPillButton extends StatefulWidget {
  const BBPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = BBButtonVariant.primary,
    this.size = SKButtonSize.lg,
    this.fullWidth = true,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final BBButtonVariant variant;
  final SKButtonSize size;
  final bool fullWidth;

  @override
  State<BBPillButton> createState() => _BBPillButtonState();
}

class _BBPillButtonState extends State<BBPillButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    final disabled = widget.onPressed == null;
    final h = switch (widget.size) {
      SKButtonSize.sm => 44.0,
      SKButtonSize.md => 50.0,
      SKButtonSize.lg => 56.0,
    };
    final edge = widget.size == SKButtonSize.sm ? 3.0 : 5.0;
    final fs = widget.size == SKButtonSize.sm ? 15.0 : 17.0;

    late Color fill, fg, edgeColor;
    Color? border;
    switch (widget.variant) {
      case BBButtonVariant.primary:
        fill = c.sun;
        fg = c.onSun;
        edgeColor = c.sunEdge;
      case BBButtonVariant.accent:
        fill = c.sun;
        fg = c.onSun;
        edgeColor = c.sunEdge;
      case BBButtonVariant.outline:
        fill = c.elevated;
        fg = c.accent;
        edgeColor = SKColors.grape200;
        border = c.accent;
    }
    if (disabled) {
      fill = c.hairline;
      fg = c.textTertiary;
      edgeColor = c.hairline;
      border = null;
    }

    // Fixed-height pill: label follows system text size up to 1.3x.
    final mq = MediaQuery.of(context);
    final labelScaler = mq.textScaler.clamp(maxScaleFactor: 1.3);
    final radius = BorderRadius.circular(20);
    final press = _down && !disabled && !BBMotion.reduced(context) ? 3.0 : 0.0;

    final face = AnimatedContainer(
      duration: BBMotion.adapt(context, BBMotion.press),
      curve: BBMotion.pressDown,
      transform: Matrix4.translationValues(0, press, 0),
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        color: fill,
        gradient: !disabled && widget.variant != BBButtonVariant.outline
            ? const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [SKColors.sun300, SKColors.sun400],
              )
            : null,
        borderRadius: radius,
        border: border == null ? null : Border.all(color: border, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              textScaler: labelScaler,
              style: SKTextStyles.button.copyWith(color: fg, fontSize: fs),
            ),
          ),
          if (widget.icon != null) ...[
            const SizedBox(width: 8),
            Icon(widget.icon, size: 20, color: fg),
          ],
        ],
      ),
    );

    final button = Semantics(
      button: true,
      enabled: !disabled,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: disabled ? null : (_) => setState(() => _down = true),
        onTapUp: disabled ? null : (_) => setState(() => _down = false),
        onTapCancel: disabled ? null : () => setState(() => _down = false),
        onTap: widget.onPressed,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            if (!disabled)
              Positioned(
                left: 0,
                right: 0,
                top: edge,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: edgeColor,
                    borderRadius: radius,
                  ),
                ),
              ),
            // Non-positioned child sizes the stack (works with IntrinsicWidth).
            Padding(
              padding: EdgeInsets.only(bottom: edge),
              child: face,
            ),
          ],
        ),
      ),
    );

    return widget.fullWidth
        ? SizedBox(width: double.infinity, child: button)
        : IntrinsicWidth(child: button);
  }
}

/// Primary violet CTA. Pass [tone] for the yellow accent variant.
class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool fullWidth;
  final SKButtonSize size;
  final BBButtonVariant tone;

  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.fullWidth = true,
    this.size = SKButtonSize.lg,
    this.tone = BBButtonVariant.primary,
  });

  @override
  Widget build(BuildContext context) => BBPillButton(
        label: label,
        icon: icon,
        onPressed: onPressed,
        fullWidth: fullWidth,
        size: size,
        variant: tone,
      );
}

/// Outline pill (site `outline` variant).
class SecondaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool fullWidth;

  const SecondaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.fullWidth = false,
  });

  @override
  Widget build(BuildContext context) => BBPillButton(
        label: label,
        icon: icon,
        onPressed: onPressed,
        fullWidth: fullWidth,
        size: SKButtonSize.sm,
        variant: BBButtonVariant.outline,
      );
}

/// Danger-toned button — confirm before executing at the call site.
class DestructiveButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  const DestructiveButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Material(
      color: c.dangerSoft,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onPressed,
        child: Container(
          height: SKSpacing.tapTarget,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: c.danger),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SKTextStyles.small.copyWith(
                    color: c.danger,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
