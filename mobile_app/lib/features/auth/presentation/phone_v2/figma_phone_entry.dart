import 'package:flutter/material.dart';

import '../../domain/phone_mask.dart';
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

  @override
  Widget build(BuildContext context) {
    String label(String ru, String kk) => kazakh ? kk : ru;
    return FigmaAuthScaffold(
      body: Column(
        children: [
          FigmaAuthHeader(
            title: label('Вход по телефону', 'Телефон арқылы кіру'),
            onBack: onBack,
          ),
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
                  style: const TextStyle(
                    fontFamily: 'AuthRubik',
                    letterSpacing: 0,
                    fontVariations: [FontVariation('wght', 600)],
                    fontSize: 28,
                    height: 34 / 28,
                    color: Color(0xff3a1380),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  label('Номер казахстанского оператора.',
                      'Қазақстан операторының нөмірі.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    letterSpacing: 0,
                    fontVariations: [FontVariation('wght', 500)],
                    fontSize: 15,
                    height: 21 / 15,
                    color: Color(0xff6b6285),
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
                  TextButton(
                    key: const ValueKey('v2-phone-password'),
                    onPressed: onPassword,
                    child: Text(
                      label('Войти по паролю', 'Құпиясөзбен кіру'),
                      style: const TextStyle(
                        letterSpacing: 0,
                        fontVariations: [FontVariation('wght', 600)],
                        fontSize: 15,
                        height: 22 / 15,
                        color: Color(0xff481b94),
                      ),
                    ),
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
