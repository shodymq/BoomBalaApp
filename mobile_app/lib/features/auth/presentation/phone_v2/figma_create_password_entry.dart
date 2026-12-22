import 'package:flutter/material.dart';

import '../../../../core/figma/figma_screen.dart';
import 'figma_auth_controls.dart';

class FigmaCreatePasswordEntry extends StatelessWidget {
  const FigmaCreatePasswordEntry({
    super.key,
    required this.password,
    required this.focusNode,
    required this.kazakh,
    required this.passwordLength,
    required this.minimumLength,
    required this.maximumLength,
    required this.showPassword,
    required this.passwordError,
    required this.message,
    required this.consent,
    required this.busy,
    required this.canSubmit,
    required this.onBack,
    required this.onChanged,
    required this.onTogglePassword,
    required this.onConsentChanged,
    required this.onSubmit,
  });

  final TextEditingController password;
  final FocusNode focusNode;
  final bool kazakh;
  final int passwordLength;
  final int minimumLength;
  final int maximumLength;
  final bool showPassword;
  final bool passwordError;
  final String? message;
  final bool consent;
  final bool busy;
  final bool canSubmit;
  final VoidCallback? onBack;
  final ValueChanged<String> onChanged;
  final VoidCallback onTogglePassword;
  final ValueChanged<bool> onConsentChanged;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    String label(String ru, String kk) => kazakh ? kk : ru;
    final tooLong = passwordLength > maximumLength;

    return FigmaAuthScaffold(
      header: FigmaAuthHeader(
        title: label('Создайте пароль', 'Құпиясөз жасаңыз'),
        onBack: onBack,
      ),
      body: Column(
        children: [
          const SizedBox(height: 2),
          Image.asset(
            'assets/figma_password/privacy.png',
            width: 166,
            height: 166,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FigmaAuthField(
                  key: const ValueKey('v2-password'),
                  fieldKey: const ValueKey('v2-password-input'),
                  label: label('Пароль', 'Құпиясөз'),
                  controller: password,
                  focusNode: focusNode,
                  hint: label(
                    'Не менее $minimumLength символов',
                    'Кемінде $minimumLength таңба',
                  ),
                  keyboardType: TextInputType.visiblePassword,
                  autofillHints: const [AutofillHints.newPassword],
                  obscure: !showPassword,
                  error: passwordError,
                  onChanged: onChanged,
                  onSubmitted: onSubmit,
                  suffix: ListenableBuilder(
                    listenable: focusNode,
                    builder: (context, _) {
                      if (!focusNode.hasFocus) {
                        return const SizedBox.shrink();
                      }
                      return IconButton(
                        key: const ValueKey('v2-toggle-password'),
                        tooltip: showPassword
                            ? label('Скрыть пароль', 'Құпиясөзді жасыру')
                            : label('Показать пароль', 'Құпиясөзді көрсету'),
                        onPressed: onTogglePassword,
                        icon: const Icon(
                          Icons.visibility_outlined,
                          color: Color(0xff481b94),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label(
                    'Минимум $minimumLength символов. Цифры и заглавные буквы не обязательны.',
                    'Кемінде $minimumLength таңба. Сан мен бас әріп міндетті емес.',
                  ),
                  style: TextStyle(
                    fontVariations: const [FontVariation('wght', 400)],
                    fontSize: 13,
                    height: 18 / 13,
                    color: figmaColor(context, figmaMuted),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label(
                    'Введено: $passwordLength из $minimumLength',
                    'Енгізілді: $passwordLength / $minimumLength',
                  ),
                  key: const ValueKey('v2-length'),
                  style: TextStyle(
                    fontVariations: const [FontVariation('wght', 600)],
                    fontSize: 13,
                    height: 18 / 13,
                    color: passwordLength >= minimumLength
                        ? const Color(0xff481b94)
                        : const Color(0xff6b6285),
                  ),
                ),
                if (tooLong || message != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    tooLong
                        ? label(
                            'Пароль не должен превышать $maximumLength символов.',
                            'Құпиясөз $maximumLength таңбадан аспауы керек.',
                          )
                        : message!,
                    key: const ValueKey('v2-create-error'),
                    style: const TextStyle(
                      fontSize: 13,
                      height: 18 / 13,
                      color: Color(0xffb3261e),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                CheckboxListTile(
                  key: const ValueKey('v2-consent'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: const Color(0xff481b94),
                  value: consent,
                  onChanged:
                      busy ? null : (value) => onConsentChanged(value ?? false),
                  title: Text(
                    label(
                      'Я согласен(на) на обработку персональных данных',
                      'Жеке деректерді өңдеуге келісемін',
                    ),
                    style: TextStyle(
                      fontVariations: const [FontVariation('wght', 500)],
                      fontSize: 14,
                      height: 19 / 14,
                      color: figmaColor(context, figmaInk),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      action: FigmaAuthButton(
        buttonKey: const ValueKey('v2-create-submit'),
        label: label('Создать аккаунт', 'Аккаунт құру'),
        onPressed: canSubmit && !busy ? onSubmit : null,
        busy: busy,
      ),
    );
  }
}
