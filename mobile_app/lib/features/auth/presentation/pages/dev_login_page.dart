import 'package:flutter/material.dart';

import '../../../../app/di/service_registry.dart';
import '../../../../core/design_system/foundations/sk_tokens.dart';
import '../../../../core/design_system/widgets/primary_button.dart';

/// Local development sign-in. The phone, verification id and one-time credential come from the local CLI
/// (`scripts/issue_dev_login.py`). Nothing is stored: the values live only in this page and are cleared on exit.
/// The entry point exists only in a debug development build (see AppEnvironment.devLoginEnabled).
class DevLoginPage extends StatefulWidget {
  const DevLoginPage({super.key});

  @override
  State<DevLoginPage> createState() => _DevLoginPageState();
}

class _DevLoginPageState extends State<DevLoginPage> {
  final _phone = TextEditingController();
  final _verificationId = TextEditingController();
  final _credential = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.clear();
    _verificationId.clear();
    _credential.clear();
    _phone.dispose();
    _verificationId.dispose();
    _credential.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      !_busy &&
      _phone.text.trim().isNotEmpty &&
      _verificationId.text.trim().isNotEmpty &&
      _credential.text.trim().isNotEmpty;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ServiceRegistry.mobileAuthController;
    await auth.signInWithDevCredential(
      phone: _phone.text.trim(),
      verificationId: _verificationId.text.trim(),
      credential: _credential.text.trim(),
    );
    if (!mounted) return;
    // The credential is single-use: drop it now, whatever the answer was.
    _credential.clear();
    if (auth.isAuthenticated) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _busy = false;
      _error = auth.errorMessage ?? 'Не удалось войти.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Локальный вход (dev)')),
      body: ListView(
        padding: const EdgeInsets.all(SK.s5),
        children: [
          Text(
            'Только для локального сервера разработки. Значения берутся из CLI, '
            'credential одноразовый и не сохраняется.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: SK.s4),
          TextField(
            key: const ValueKey('dev-login-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Телефон из CLI'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: SK.s3),
          TextField(
            key: const ValueKey('dev-login-verification-id'),
            controller: _verificationId,
            decoration: const InputDecoration(labelText: 'verification_id'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: SK.s3),
          TextField(
            key: const ValueKey('dev-login-credential'),
            controller: _credential,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'credential (одноразовый)'),
            onChanged: (_) => setState(() {}),
          ),
          if (_error != null) ...[
            const SizedBox(height: SK.s3),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          const SizedBox(height: SK.s5),
          PrimaryButton(
            label: _busy ? 'Входим…' : 'Войти',
            onPressed: _canSubmit ? _submit : null,
          ),
        ],
      ),
    );
  }
}
