import 'package:flutter/material.dart';

import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../controllers/mobile_auth_controller.dart';

/// Parsed output of `backend/scripts/issue_dev_login.py`.
class DevLoginCredential {
  const DevLoginCredential({
    required this.verificationId,
    required this.credential,
  });

  final String verificationId;
  final String credential;
}

/// Accepts the CLI output verbatim (`verification_id=...` and `credential=...`
/// lines, in any order) so it can be pasted as one block.
DevLoginCredential? parseDevLoginOutput(String raw) {
  String? verificationId;
  String? credential;
  for (final line in raw.split(RegExp(r'[\r\n]+'))) {
    final index = line.indexOf('=');
    if (index <= 0) continue;
    final key = line.substring(0, index).trim();
    final value = line.substring(index + 1).trim();
    if (key == 'verification_id') verificationId = value;
    if (key == 'credential') credential = value;
  }
  if (verificationId == null ||
      verificationId.isEmpty ||
      credential == null ||
      credential.isEmpty) {
    return null;
  }
  return DevLoginCredential(
    verificationId: verificationId,
    credential: credential,
  );
}

/// Debug-only entry point. The caller must already have checked
/// `kDebugMode && controller.canDevLogin`; this re-checks `canDevLogin`.
Future<void> showDevLoginSheet(
  BuildContext context,
  MobileAuthController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: SKTheme.of(context).colors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(SKRadius.xl)),
    ),
    builder: (_) => _DevLoginSheet(controller: controller),
  );
}

class _DevLoginSheet extends StatefulWidget {
  const _DevLoginSheet({required this.controller});

  final MobileAuthController controller;

  @override
  State<_DevLoginSheet> createState() => _DevLoginSheetState();
}

class _DevLoginSheetState extends State<_DevLoginSheet> {
  final _phone = TextEditingController();
  final _output = TextEditingController();
  String? _error;

  @override
  void dispose() {
    // The credential is single-use; never keep it around.
    _phone.clear();
    _output.clear();
    _phone.dispose();
    _output.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final parsed = parseDevLoginOutput(_output.text);
    if (_phone.text.trim().isEmpty || parsed == null) {
      setState(() => _error =
          'Введите телефон и вставьте вывод issue_dev_login.py (verification_id и credential).');
      return;
    }
    final navigator = Navigator.of(context);
    await widget.controller.loginWithDevCredential(
      phone: _phone.text,
      verificationId: parsed.verificationId,
      credential: parsed.credential,
    );
    if (!mounted) return;
    if (widget.controller.isAuthenticated) {
      navigator.pop();
    } else {
      setState(() => _error = widget.controller.errorMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = SKTheme.of(context).colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        SKSpacing.x5,
        SKSpacing.x5,
        SKSpacing.x5,
        MediaQuery.viewInsetsOf(context).bottom + SKSpacing.x5,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Dev-вход (только локально)',
              style: SKTextStyles.h1
                  .copyWith(color: SKTheme.of(context).colors.textPrimary),
            ),
            const SizedBox(height: SKSpacing.x2),
            Text(
              'Одноразовые данные из backend/scripts/issue_dev_login.py. '
              'Существующий пользователь, ограниченный TTL.',
              style: SKTextStyles.small.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: SKSpacing.x4),
            TextField(
              key: const ValueKey('dev-login-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Телефон (+7...)'),
            ),
            const SizedBox(height: SKSpacing.x3),
            TextField(
              key: const ValueKey('dev-login-output'),
              controller: _output,
              minLines: 3,
              maxLines: 4,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'verification_id= и credential=',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: SKSpacing.x3),
              Text(
                _error!,
                style: SKTextStyles.body.copyWith(color: c.danger),
              ),
            ],
            const SizedBox(height: SKSpacing.x4),
            ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) => PrimaryButton(
                label: 'Войти',
                onPressed: widget.controller.isBusy ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
