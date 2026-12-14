import 'package:flutter/material.dart';

import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../../auth/domain/sign_in_methods.dart';
import '../../../auth/presentation/controllers/sign_in_methods_controller.dart';
import '../../../auth/presentation/phone_v2/phone_v2_widgets.dart';
import '../security_deps.dart';
import '../security_texts.dart';
import 'security_widgets.dart';

/// Link / unlink Google and Apple over the existing [SignInMethodsRepository].
/// Every change needs a FRESH provider sign-in (never a cached token); the
/// last-method guard is mirrored here and the server stays authoritative.
class SignInMethodsSection extends StatefulWidget {
  const SignInMethodsSection({
    super.key,
    required this.deps,
    required this.methods,
    required this.onChanged,
  });

  final SecurityDeps deps;
  final SignInMethods methods;
  final VoidCallback onChanged;

  @override
  State<SignInMethodsSection> createState() => _SignInMethodsSectionState();
}

class _SignInMethodsSectionState extends State<SignInMethodsSection> {
  late final SignInMethodsController? _c;

  @override
  void initState() {
    super.initState();
    final repo = widget.deps.signInMethods;
    _c = repo == null ? null : SignInMethodsController(repository: repo);
    _c?.addListener(_rebuild);
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c?.removeListener(_rebuild);
    _c?.dispose();
    super.dispose();
  }

  static String _label(String m) => m == 'apple' ? 'Apple' : 'Google';

  ClerkStepUp? _provider(String method) {
    for (final s in widget.deps.clerkStepUps) {
      if (s.methodId == method) return s;
    }
    return null;
  }

  Future<void> _link(ClerkStepUp provider) async {
    final c = _c!;
    String token;
    try {
      token = await provider.request(context);
    } catch (_) {
      return; // cancelled or failed at the provider: nothing was sent
    }
    if (!mounted) return;
    if (await c.link(token)) widget.onChanged();
  }

  Future<void> _unlink(SignInIdentity i) async {
    final c = _c!;
    final provider = _provider(i.method);
    if (provider == null) return;
    final l = AppL10n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          l.t(
            'Отвязать ${_label(i.method)}?',
            '${_label(i.method)} ажырату керек пе?',
          ),
        ),
        content: Text(
          l.t(
            'Войти через этот способ больше не получится. Потребуется свежий вход через ${_label(i.method)}.',
            'Бұл тәсілмен енді кіру мүмкін болмайды. ${_label(i.method)} арқылы жаңа кіру қажет.',
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('confirm-cancel'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.t('Отмена', 'Бас тарту')),
          ),
          TextButton(
            key: const ValueKey('confirm-ok'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.t('Отвязать', 'Ажырату')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    String token;
    try {
      token = await provider.request(context);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (await c.unlink(i.id, SignInProof.clerk(token))) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final c = SKTheme.of(context).colors;
    final controller = _c;
    final methods = widget.methods;
    final busy = controller?.isBusy ?? false;
    final linkable = [
      for (final s in widget.deps.clerkStepUps)
        if (controller != null && !methods.has(s.methodId)) s,
    ];
    final err = controller?.errorCode;
    return SecuritySectionCard(
      title: l.t('Способы входа', 'Кіру тәсілдері'),
      children: [
        for (final i in methods.identities)
          Row(
            children: [
              Expanded(
                child: Text(
                  _methodText(l, i.method),
                  key: ValueKey('sec-method-${i.id}'),
                  style: SKTextStyles.body.copyWith(color: c.textPrimary),
                ),
              ),
              if (controller != null &&
                  (i.method == 'google' || i.method == 'apple') &&
                  _provider(i.method) != null)
                TextButton(
                  key: ValueKey('sec-unlink-${i.id}'),
                  onPressed: busy || !methods.canUnlink(i.id)
                      ? null
                      : () => _unlink(i),
                  child: Text(l.t('Отвязать', 'Ажырату')),
                ),
            ],
          ),
        if (controller != null &&
            methods.identities.length == 1 &&
            !methods.phoneSignIn)
          SecurityNote(
            l.t(
              'Это единственный способ входа, его нельзя отвязать.',
              'Бұл жалғыз кіру тәсілі, оны ажыратуға болмайды.',
            ),
          ),
        for (final s in linkable)
          PhoneV2PrimaryButton(
            key: ValueKey('sec-link-${s.methodId}'),
            variant: BBButtonVariant.outline,
            busy: busy,
            label: l.t('Привязать ${s.label}', '${s.label} қосу'),
            onPressed: () => _link(s),
          ),
        if (err != null)
          Text(
            securityErrorText(l, err),
            key: const ValueKey('sec-methods-error'),
            style: SKTextStyles.body.copyWith(color: c.danger),
          ),
      ],
    );
  }

  static String _methodText(AppL10n l, String m) => switch (m) {
        'google' => 'Google',
        'apple' => 'Apple',
        'phone' || 'whatsapp' => l.t('Телефон', 'Телефон'),
        _ => l.t('Другой способ', 'Басқа тәсіл'),
      };
}
