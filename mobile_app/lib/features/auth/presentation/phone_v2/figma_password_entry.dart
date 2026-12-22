import 'package:flutter/material.dart';

import '../../domain/phone_mask.dart';
import 'figma_auth_controls.dart';

class FigmaPasswordEntry extends StatelessWidget {
  const FigmaPasswordEntry({
    super.key,
    required this.phone,
    required this.password,
    required this.phoneFocus,
    required this.passwordFocus,
    required this.kazakh,
    required this.phoneError,
    required this.passwordError,
    required this.message,
    required this.showPassword,
    required this.canSubmit,
    required this.busy,
    required this.onBack,
    required this.onChanged,
    required this.onSubmit,
    required this.onForgot,
    required this.onCreate,
    required this.onTogglePassword,
    required this.onUseKey,
  });

  final TextEditingController phone;
  final TextEditingController password;
  final FocusNode phoneFocus;
  final FocusNode passwordFocus;
  final bool kazakh;
  final bool phoneError;
  final bool passwordError;
  final String? message;
  final bool showPassword;
  final bool canSubmit;
  final bool busy;
  final VoidCallback? onBack;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmit;
  final VoidCallback? onForgot;
  final VoidCallback? onCreate;
  final VoidCallback onTogglePassword;
  final VoidCallback? onUseKey;

  @override
  Widget build(BuildContext context) {
    String label(String ru, String kk) => kazakh ? kk : ru;
    return FigmaAuthScaffold(
      header: FigmaAuthHeader(
        title: label('Вход по паролю', 'Құпиясөзбен кіру'),
        onBack: onBack,
      ),
      body: Column(
        children: [
          const SizedBox(height: 3),
          Image.asset(
            'assets/figma_password/privacy.png',
            width: 176,
            height: 174,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 34),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                FigmaAuthField(
                  fieldKey: const ValueKey('v2-signin-phone'),
                  label: label('Номер телефона', 'Телефон нөмірі'),
                  controller: phone,
                  focusNode: phoneFocus,
                  hint: '+7  (___) ___-__-__',
                  keyboardType: TextInputType.phone,
                  inputFormatters: const [KzPhoneMaskFormatter()],
                  autofillHints: const [AutofillHints.telephoneNumber],
                  error: phoneError,
                  subtle: true,
                  onChanged: onChanged,
                ),
                const SizedBox(height: 27),
                FigmaAuthField(
                  key: const ValueKey('v2-password'),
                  label: label('Пароль', 'Құпиясөз'),
                  controller: password,
                  focusNode: passwordFocus,
                  hint: '••••••••',
                  keyboardType: TextInputType.visiblePassword,
                  autofillHints: const [AutofillHints.password],
                  obscure: !showPassword,
                  error: passwordError,
                  onChanged: onChanged,
                  onSubmitted: onSubmit,
                  suffix: ListenableBuilder(
                    listenable: passwordFocus,
                    builder: (context, _) {
                      if (!passwordFocus.hasFocus) {
                        return const SizedBox.shrink();
                      }
                      return IconButton(
                        key: const ValueKey('v2-toggle-password'),
                        tooltip: showPassword
                            ? label('Скрыть пароль', 'Құпиясөзді жасыру')
                            : label('Показать пароль', 'Құпиясөзді көрсету'),
                        onPressed: onTogglePassword,
                        icon: Icon(
                          showPassword
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          color: const Color(0xff481b94),
                        ),
                      );
                    },
                  ),
                ),
                if (message != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message!,
                      style: const TextStyle(color: Color(0xffb3261e)),
                    ),
                  ),
                const SizedBox(height: 13),
                if (onForgot != null)
                  FigmaAuthLink(
                    key: const ValueKey('v2-signin-forgot'),
                    label: label('Забыли пароль?', 'Құпиясөзді ұмыттыңыз ба?'),
                    onPressed: busy ? null : onForgot,
                  ),
                if (onCreate != null)
                  FigmaAuthLink(
                    key: const ValueKey('v2-signin-create'),
                    label: label('Создать аккаунт', 'Аккаунт құру'),
                    onPressed: busy ? null : onCreate,
                  ),
                if (onUseKey != null)
                  FigmaAuthLink(
                    key: const ValueKey('v2-signin-use-key'),
                    label: label(
                        'Войти по ключу аккаунта', 'Аккаунт кілтімен кіру'),
                    onPressed: busy ? null : onUseKey,
                  ),
              ],
            ),
          ),
        ],
      ),
      action: FigmaAuthButton(
        buttonKey: const ValueKey('v2-signin-submit'),
        label: label('Войти', 'Кіру'),
        onPressed: canSubmit ? onSubmit : null,
        busy: busy,
      ),
    );
  }
}
