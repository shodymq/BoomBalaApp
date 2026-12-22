import 'package:flutter/material.dart';

import '../../domain/phone_mask.dart';
import '../../../../core/figma/figma_screen.dart';
import 'figma_auth_controls.dart';

class FigmaPhoneEntry extends StatelessWidget {
  const FigmaPhoneEntry({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.kazakh,
    required this.error,
    required this.canContinue,
    required this.onChanged,
    required this.onBack,
    required this.onContinue,
    required this.onPassword,
    required this.onCreate,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool kazakh;
  final bool error;
  final bool canContinue;
  final ValueChanged<String> onChanged;
  final VoidCallback onBack;
  final VoidCallback onContinue;
  final VoidCallback? onPassword;
  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) {
    String label(String ru, String kk) => kazakh ? kk : ru;
    return FigmaAuthScaffold(
      header: FigmaAuthHeader(
        title: label('Вход по телефону', 'Телефон арқылы кіру'),
        onBack: onBack,
      ),
      body: Column(
        children: [
          const SizedBox(height: 14),
          Image.asset(
            'assets/figma_phone/phone.png',
            width: 198,
            height: 188,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                Text(
                  label('Ваш номер телефона', 'Телефон нөміріңіз'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'AuthRubik',
                    letterSpacing: 0,
                    fontVariations: const [FontVariation('wght', 600)],
                    fontSize: 28,
                    height: 34 / 28,
                    color:
                        figmaIsDark(context) ? figmaDarkHeading : figmaPurple,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  label('Номер казахстанского оператора.',
                      'Қазақстан операторының нөмірі.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    letterSpacing: 0,
                    fontVariations: const [FontVariation('wght', 500)],
                    fontSize: 15,
                    height: 21 / 15,
                    color: figmaColor(context, figmaMuted),
                  ),
                ),
                const SizedBox(height: 37),
                FigmaAuthField(
                  label: label('Номер телефона', 'Телефон нөмірі'),
                  fieldKey: const ValueKey('v2-phone'),
                  controller: controller,
                  focusNode: focusNode,
                  hint: '+7  (___) ___-__-__',
                  keyboardType: TextInputType.phone,
                  inputFormatters: const [KzPhoneMaskFormatter()],
                  autofillHints: const [AutofillHints.telephoneNumber],
                  error: error,
                  onChanged: onChanged,
                  onSubmitted: onContinue,
                ),
                if (error)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      label('Введите корректный номер телефона',
                          'Телефон нөмірін дұрыс енгізіңіз'),
                      style: const TextStyle(color: Color(0xffb3261e)),
                    ),
                  ),
                if (onPassword != null)
                  FigmaAuthLink(
                    key: const ValueKey('v2-phone-password'),
                    label: label('Войти по паролю', 'Құпиясөзбен кіру'),
                    onPressed: onPassword!,
                  ),
                if (onCreate != null)
                  FigmaAuthLink(
                    key: const ValueKey('v2-phone-create'),
                    label: label('Создать аккаунт', 'Аккаунт құру'),
                    onPressed: onCreate!,
                  ),
              ],
            ),
          ),
        ],
      ),
      action: FigmaAuthButton(
        buttonKey: const ValueKey('v2-phone-continue'),
        label: label('Продолжить', 'Жалғастыру'),
        onPressed: canContinue ? onContinue : null,
      ),
    );
  }
}
