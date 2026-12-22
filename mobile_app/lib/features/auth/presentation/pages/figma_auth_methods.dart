import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const _assets = 'assets/figma_auth';

class FigmaAuthMethods extends StatelessWidget {
  const FigmaAuthMethods({
    super.key,
    this.phone,
    this.google,
    this.apple,
    this.guest,
    this.kazakh = false,
    this.error,
    this.busy = false,
    this.footer,
  });

  final VoidCallback? phone;
  final VoidCallback? google;
  final VoidCallback? apple;
  final VoidCallback? guest;
  final bool kazakh;
  final String? error;
  final bool busy;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    String label(String ru, String kk) => kazakh ? kk : ru;
    return Theme(
      data: ThemeData(
        brightness: Brightness.dark,
        fontFamily: 'AuthNunito',
        splashFactory: InkRipple.splashFactory,
      ),
      child: Scaffold(
        backgroundColor: const Color(0xff2b0d66),
        body: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          final scale = (width / 390).clamp(0.75, 1.15);
          double u(double value) => value * scale;
          return Stack(
            children: [
              const Positioned.fill(
                  child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xff8f42ff),
                      Color(0xff5a1fc8),
                      Color(0xff2b0d66)
                    ],
                  ),
                ),
                child: SizedBox.expand(),
              )),
              Positioned(
                top: u(400),
                left: 0,
                right: 0,
                bottom: 0,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x0035127a),
                        Color(0xeb35127a),
                        Color(0xff2e0f6e),
                        Color(0xff2b0d66),
                      ],
                      stops: [0, 0.22, 0.40, 1],
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                  child: SafeArea(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: u(24)),
                    child: Column(
                      children: [
                        SizedBox(height: u(22)),
                        SizedBox(
                          width: u(350),
                          height: u(350),
                          child: Stack(
                            alignment: Alignment.center,
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                left: u(-45),
                                top: u(-62.5),
                                width: u(440),
                                height: u(440),
                                child: SvgPicture.asset('$_assets/glow.svg'),
                              ),
                              Transform.scale(
                                scale: 1.025,
                                child: Image.asset('$_assets/mascot.png',
                                    width: u(350), height: u(350)),
                              ),
                              Positioned(
                                top: u(-22),
                                child: Image.asset('$_assets/logo.png',
                                    width: u(140), height: u(46.667)),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: u(24)),
                        Text(
                          label('Добро пожаловать!', 'Қош келдіңіз!'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontFamily: 'AuthRubik',
                              fontSize: u(30),
                              height: 1.2,
                              fontWeight: FontWeight.w400,
                              fontVariations: const [
                                FontVariation('wght', 600)
                              ],
                              color: Colors.white),
                        ),
                        SizedBox(height: u(24)),
                        if (phone != null)
                          _MethodButton(
                            label: label(
                                'Войти по телефону', 'Телефон арқылы кіру'),
                            onPressed: busy ? null : phone,
                            kind: _ButtonKind.phone,
                          ),
                        if (google != null) ...[
                          if (phone != null) SizedBox(height: u(12)),
                          _MethodButton(
                              label: label('Продолжить с Google',
                                  'Google-мен жалғастыру'),
                              onPressed: busy ? null : google,
                              kind: _ButtonKind.google),
                        ],
                        if (apple != null) ...[
                          if (phone != null || google != null)
                            SizedBox(height: u(12)),
                          _MethodButton(
                              label:
                                  label('Продолжить с Apple', 'Apple-мен кіру'),
                              onPressed: busy ? null : apple,
                              kind: _ButtonKind.apple),
                        ],
                        if (guest != null) ...[
                          SizedBox(height: u(18)),
                          SizedBox(
                            height: 22,
                            child: TextButton(
                              onPressed: busy ? null : guest,
                              style: TextButton.styleFrom(
                                minimumSize: Size.zero,
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                label('Продолжить без входа',
                                    'Кірмей жалғастыру'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  letterSpacing: 0.25,
                                  fontFamily: 'AuthNunitoVariable',
                                  fontWeight: FontWeight.w400,
                                  fontVariations: [FontVariation('wght', 525)],
                                  height: 22 / 16,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (error != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(error!,
                                  style: const TextStyle(color: Colors.white))),
                        if (footer != null) footer!,
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              )),
            ],
          );
        }),
      ),
    );
  }
}

enum _ButtonKind { phone, google, apple }

class _MethodButton extends StatelessWidget {
  const _MethodButton(
      {required this.label, required this.onPressed, required this.kind});

  final String label;
  final VoidCallback? onPressed;
  final _ButtonKind kind;

  @override
  Widget build(BuildContext context) {
    final phone = kind == _ButtonKind.phone;
    final apple = kind == _ButtonKind.apple;
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: phone
            ? const [
                BoxShadow(color: Color(0xffb86a00), offset: Offset(0, 6)),
                BoxShadow(
                    color: Color(0x59ffb300),
                    offset: Offset(0, 19),
                    blurRadius: 24,
                    spreadRadius: -2),
              ]
            : apple
                ? const [
                    BoxShadow(color: Color(0x80000000), offset: Offset(0, 5))
                  ]
                : const [
                    BoxShadow(color: Color(0x591a0650), offset: Offset(0, 5)),
                    BoxShadow(
                        color: Color(0x401a0650),
                        offset: Offset(0, 14),
                        blurRadius: 22,
                        spreadRadius: -4),
                  ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: apple
              ? const BorderSide(color: Color(0x4dffffff), width: 1.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: phone
                ? null
                : apple
                    ? Colors.black
                    : Colors.white,
            gradient: phone
                ? const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xffffe066), Color(0xffffb300)],
                  )
                : null,
          ),
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(
              height: 58,
              width: double.infinity,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (phone)
                    const Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: 2,
                      child: ColoredBox(color: Color(0x99ffffff)),
                    ),
                  Transform.translate(
                    offset: Offset(phone ? 0 : -3, phone ? 0 : -2),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (!phone) ...[
                          SvgPicture.asset(
                              '$_assets/${apple ? 'apple' : 'google'}.svg',
                              width: 20,
                              height: 20),
                          const SizedBox(width: 12),
                        ],
                        Flexible(
                            child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: phone
                                ? 'AuthRubik'
                                : apple
                                    ? 'AuthNunitoVariable'
                                    : 'AuthNunito',
                            letterSpacing: phone ? null : 0,
                            fontSize: phone ? 18 : 16,
                            height: phone ? 24 / 18 : 22 / 16,
                            fontWeight: phone || apple
                                ? FontWeight.w400
                                : FontWeight.w600,
                            fontVariations: phone
                                ? const [FontVariation('wght', 600)]
                                : apple
                                    ? const [FontVariation('wght', 500)]
                                    : null,
                            color: phone
                                ? const Color(0xff2a0c63)
                                : apple
                                    ? Colors.white
                                    : const Color(0xff231048),
                          ),
                        )),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
