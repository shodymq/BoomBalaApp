import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../domain/phone_mask.dart';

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
    final top = MediaQuery.paddingOf(context).top;
    return Theme(
      data: ThemeData(
        fontFamily: 'AuthNunitoVariable',
        splashFactory: InkRipple.splashFactory,
      ),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: const Color(0xfff4f2f8),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        children: [
                          Container(
                            height: top + 74,
                            padding: EdgeInsets.only(left: 20, top: top + 13),
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                              ),
                              borderRadius: BorderRadius.vertical(
                                bottom: Radius.circular(32),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x403a1380),
                                  offset: Offset(0, 6),
                                  blurRadius: 16,
                                  spreadRadius: -4,
                                ),
                              ],
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 24,
                                  height: 29,
                                  child: InkWell(
                                    key: const ValueKey('v2-back'),
                                    onTap: onBack,
                                    child: Center(
                                      child: SvgPicture.asset(
                                        'assets/figma_phone/back.svg',
                                        width: 24,
                                        height: 24,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Text(
                                    label('Вход по телефону',
                                        'Телефон арқылы кіру'),
                                    style: const TextStyle(
                                      fontFamily: 'AuthRubik',
                                      letterSpacing: 0,
                                      fontVariations: [
                                        FontVariation('wght', 600)
                                      ],
                                      fontSize: 23,
                                      height: 29 / 23,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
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
                                  label('Ваш номер телефона',
                                      'Телефон нөміріңіз'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontFamily: 'AuthRubik',
                                    letterSpacing: 0,
                                    fontVariations: [
                                      FontVariation('wght', 600)
                                    ],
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
                                    fontVariations: [
                                      FontVariation('wght', 500)
                                    ],
                                    fontSize: 15,
                                    height: 21 / 15,
                                    color: Color(0xff6b6285),
                                  ),
                                ),
                                const SizedBox(height: 37),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    label('Номер телефона', 'Телефон нөмірі'),
                                    style: const TextStyle(
                                      letterSpacing: 0,
                                      fontVariations: [
                                        FontVariation('wght', 600)
                                      ],
                                      fontSize: 14,
                                      height: 19 / 14,
                                      color: Color(0xff231048),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 5),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(16),
                                    boxShadow: const [
                                      BoxShadow(
                                        color: Color(0x2e481b94),
                                        offset: Offset(0, 6),
                                        blurRadius: 16,
                                        spreadRadius: -2,
                                      ),
                                    ],
                                  ),
                                  child: TextField(
                                    key: const ValueKey('v2-phone'),
                                    controller: controller,
                                    focusNode: focusNode,
                                    keyboardType: TextInputType.phone,
                                    textInputAction: TextInputAction.done,
                                    inputFormatters: const [
                                      KzPhoneMaskFormatter()
                                    ],
                                    autofillHints: const [
                                      AutofillHints.telephoneNumber
                                    ],
                                    onChanged: onChanged,
                                    onSubmitted: (_) => onContinue(),
                                    style: const TextStyle(
                                      letterSpacing: 0,
                                      fontVariations: [
                                        FontVariation('wght', 500)
                                      ],
                                      fontSize: 16,
                                      height: 24 / 16,
                                      color: Color(0xff231048),
                                    ),
                                    decoration: InputDecoration(
                                      hintText: '+7  (___) ___-__-__',
                                      hintStyle: const TextStyle(
                                          color: Color(0xff6b6285)),
                                      filled: false,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 15,
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                          color: error
                                              ? const Color(0xffb3261e)
                                              : const Color(0xff481b94),
                                          width: 2,
                                        ),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(16),
                                        borderSide: BorderSide(
                                          color: error
                                              ? const Color(0xffb3261e)
                                              : const Color(0xff6a35c8),
                                          width: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (error)
                                  Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      label('Введите корректный номер телефона',
                                          'Телефон нөмірін дұрыс енгізіңіз'),
                                      style: const TextStyle(
                                          color: Color(0xffb3261e)),
                                    ),
                                  ),
                                if (onPassword != null)
                                  TextButton(
                                    key: const ValueKey('v2-phone-password'),
                                    onPressed: onPassword,
                                    child: Text(
                                      label('Войти по паролю',
                                          'Құпиясөзбен кіру'),
                                      style: const TextStyle(
                                        letterSpacing: 0,
                                        fontVariations: [
                                          FontVariation('wght', 600)
                                        ],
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
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 10),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: const [
                              BoxShadow(
                                  color: Color(0xff26085c),
                                  offset: Offset(0, 6)),
                              BoxShadow(
                                color: Color(0x66481b94),
                                offset: Offset(0, 16),
                                blurRadius: 24,
                                spreadRadius: -4,
                              ),
                            ],
                          ),
                          child: Material(
                            color: const Color(0xff481b94),
                            borderRadius: BorderRadius.circular(20),
                            clipBehavior: Clip.antiAlias,
                            child: Ink(
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xff6a35c8),
                                    Color(0xff481b94)
                                  ],
                                ),
                              ),
                              child: InkWell(
                                key: const ValueKey('v2-phone-continue'),
                                onTap: canContinue ? onContinue : null,
                                child: SizedBox(
                                  width: double.infinity,
                                  height: 58,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      const Positioned(
                                        top: 0,
                                        left: 0,
                                        right: 0,
                                        height: 2,
                                        child: ColoredBox(
                                            color: Color(0x59ffffff)),
                                      ),
                                      Text(
                                        label('Продолжить', 'Жалғастыру'),
                                        style: const TextStyle(
                                          fontFamily: 'AuthRubik',
                                          letterSpacing: 0,
                                          fontVariations: [
                                            FontVariation('wght', 600)
                                          ],
                                          fontSize: 18,
                                          height: 24 / 18,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
