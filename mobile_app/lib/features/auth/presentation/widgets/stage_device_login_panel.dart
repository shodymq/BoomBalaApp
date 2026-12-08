import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/design_system/sk_color_scheme.dart';
import '../../../../core/design_system/sk_design_tokens.dart';
import '../../../../core/design_system/sk_theme.dart';
import '../../../../core/design_system/widgets/primary_button.dart';
import '../../../../core/utils/result.dart';
import '../../domain/stage_device_login_repository.dart';
import '../controllers/mobile_auth_controller.dart';

/// Closed iPhone staging only. The caller must already have checked
/// `!kReleaseMode && controller.canStageDeviceLogin`.
class StageDeviceLoginPanel extends StatelessWidget {
  const StageDeviceLoginPanel({super.key, required this.controller});

  final MobileAuthController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final busy = controller.isBusy;
        final needsKey = switch (controller.stageDeviceLoginError) {
          StageDeviceLoginError.keyAbsent ||
          StageDeviceLoginError.rejected =>
            true,
          _ => false,
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PrimaryButton(
              key: const ValueKey('stage-device-login'),
              label: 'Войти как тестировщик',
              onPressed: busy ? null : controller.loginWithStageDevice,
            ),
            Center(
              child: TextButton(
                key: const ValueKey('stage-device-key-open'),
                onPressed: busy
                    ? null
                    : () => showStageDeviceKeySheet(context, controller),
                child: Text(
                  needsKey
                      ? 'Создать или показать ключ этого iPhone'
                      : 'Ключ этого iPhone',
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

Future<void> showStageDeviceKeySheet(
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
    builder: (_) => _StageDeviceKeySheet(controller: controller),
  );
}

class _StageDeviceKeySheet extends StatefulWidget {
  const _StageDeviceKeySheet({required this.controller});

  final MobileAuthController controller;

  @override
  State<_StageDeviceKeySheet> createState() => _StageDeviceKeySheetState();
}

class _StageDeviceKeySheetState extends State<_StageDeviceKeySheet> {
  bool _loading = true;
  String? _publicKey;
  String? _error;
  bool _absent = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _load(create: false);
  }

  Future<void> _load({required bool create}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await widget.controller.stageDevicePublicKey(create: create);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result is Success<String>) {
        _publicKey = result.data;
        _absent = false;
      } else {
        final failure = result as Failure<String>;
        _publicKey = null;
        _absent = failure is StageDeviceLoginFailure<String> &&
            failure.error == StageDeviceLoginError.keyAbsent;
        _error = _absent ? null : failure.message;
      }
    });
  }

  Future<void> _copy() async {
    final key = _publicKey;
    if (key == null) return;
    // Public key only; the private key cannot leave the Secure Enclave.
    await Clipboard.setData(ClipboardData(text: key));
    if (mounted) setState(() => _copied = true);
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
              'Ключ этого iPhone',
              style: SKTextStyles.h1.copyWith(color: SKColors.grape800),
            ),
            const SizedBox(height: SKSpacing.x2),
            Text(
              'Ключ создаётся один раз в Secure Enclave и не покидает '
              'устройство. Передайте администратору стенда только публичный '
              'ключ (по защищённому каналу); после его регистрации вход — '
              'одним нажатием.',
              style: SKTextStyles.small.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: SKSpacing.x4),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_publicKey != null) ...[
              SelectableText(
                _publicKey!,
                key: const ValueKey('stage-device-public-key'),
                style: SKTextStyles.small.copyWith(fontFamily: 'GeistMono'),
              ),
              const SizedBox(height: SKSpacing.x4),
              PrimaryButton(
                key: const ValueKey('stage-device-key-copy'),
                label: _copied ? 'Скопировано' : 'Скопировать публичный ключ',
                onPressed: _copy,
              ),
            ] else if (_absent)
              PrimaryButton(
                key: const ValueKey('stage-device-key-create'),
                label: 'Создать ключ',
                onPressed: () => _load(create: true),
              )
            else ...[
              Text(
                _error ?? 'Не удалось прочитать ключ.',
                key: const ValueKey('stage-device-key-error'),
                style: SKTextStyles.body.copyWith(color: c.danger),
              ),
              const SizedBox(height: SKSpacing.x4),
              PrimaryButton(
                label: 'Повторить',
                onPressed: () => _load(create: false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
