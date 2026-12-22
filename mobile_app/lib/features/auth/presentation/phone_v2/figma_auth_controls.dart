import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/figma/figma_screen.dart';

class FigmaAuthScaffold extends StatelessWidget {
  const FigmaAuthScaffold(
      {super.key,
      required this.header,
      required this.body,
      required this.action});

  final Widget header;
  final Widget body;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Theme(
      data: ThemeData(
        fontFamily: 'AuthNunitoVariable',
        brightness: Theme.of(context).brightness,
        splashFactory: InkRipple.splashFactory,
      ),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor:
              figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
          body: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: keyboardOpen ? MediaQuery.paddingOf(context).top : 0,
                child: const ColoredBox(color: Color(0xff8a3cff)),
              ),
              SafeArea(
                top: keyboardOpen,
                child: Column(
                  children: [
                    header,
                    Expanded(
                      child: LayoutBuilder(builder: (context, constraints) {
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                                minHeight: constraints.maxHeight),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                body,
                                if (!keyboardOpen)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        24, 20, 24, 10),
                                    child: action,
                                  ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                    if (keyboardOpen)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 8, 24, 10),
                        child: action,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FigmaAuthHeader extends StatelessWidget {
  const FigmaAuthHeader({super.key, required this.title, required this.onBack});

  final String title;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      height: top + 74,
      padding: EdgeInsets.only(left: 20, top: top + 13),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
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
              title,
              style: const TextStyle(
                fontFamily: 'AuthRubik',
                letterSpacing: 0,
                fontVariations: [FontVariation('wght', 600)],
                fontSize: 23,
                height: 29 / 23,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FigmaAuthField extends StatelessWidget {
  const FigmaAuthField({
    super.key,
    required this.label,
    required this.controller,
    required this.hint,
    this.focusNode,
    this.keyboardType,
    this.inputFormatters,
    this.autofillHints,
    this.obscure = false,
    this.error = false,
    this.subtle = false,
    this.onChanged,
    this.onSubmitted,
    this.fieldKey,
    this.suffix,
  });

  final String label;
  final TextEditingController controller;
  final String hint;
  final FocusNode? focusNode;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final Iterable<String>? autofillHints;
  final bool obscure;
  final bool error;
  final bool subtle;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmitted;
  final Key? fieldKey;
  final Widget? suffix;

  @override
  Widget build(BuildContext context) {
    final border = error
        ? const Color(0xffb3261e)
        : subtle
            ? const Color(0xffd9ccf5)
            : const Color(0xff481b94);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            letterSpacing: 0,
            fontVariations: const [FontVariation('wght', 600)],
            fontSize: 14,
            height: 19 / 14,
            color: figmaColor(context, figmaInk),
          ),
        ),
        const SizedBox(height: 5),
        DecoratedBox(
          decoration: BoxDecoration(
            color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color:
                    subtle ? const Color(0x12481b94) : const Color(0x2e481b94),
                offset: const Offset(0, 6),
                blurRadius: 16,
                spreadRadius: -2,
              ),
            ],
          ),
          child: TextField(
            key: fieldKey,
            controller: controller,
            focusNode: focusNode,
            keyboardType: keyboardType,
            textInputAction: TextInputAction.done,
            inputFormatters: inputFormatters,
            autofillHints: autofillHints,
            obscureText: obscure,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: onChanged,
            onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
            style: TextStyle(
              letterSpacing: 0,
              fontVariations: const [FontVariation('wght', 500)],
              fontSize: 16,
              height: 24 / 16,
              color: figmaColor(context, figmaInk),
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: figmaColor(context, figmaMuted)),
              filled: false,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(color: border, width: subtle ? 1.5 : 2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide(
                  color: error ? border : const Color(0xff6a35c8),
                  width: 2,
                ),
              ),
              suffixIcon: suffix,
              suffixIconConstraints: const BoxConstraints(maxHeight: 51),
            ),
          ),
        ),
      ],
    );
  }
}

class FigmaAuthButton extends StatelessWidget {
  const FigmaAuthButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.buttonKey,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Key? buttonKey;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0xff26085c), offset: Offset(0, 6)),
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
              colors: [Color(0xff6a35c8), Color(0xff481b94)],
            ),
          ),
          child: InkWell(
            key: buttonKey,
            onTap: busy ? null : onPressed,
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
                    child: ColoredBox(color: Color(0x59ffffff)),
                  ),
                  if (busy)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Text(
                      label,
                      style: const TextStyle(
                        fontFamily: 'AuthRubik',
                        letterSpacing: 0,
                        fontVariations: [FontVariation('wght', 600)],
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
    );
  }
}

class FigmaAuthLink extends StatelessWidget {
  const FigmaAuthLink({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor:
            figmaIsDark(context) ? figmaDarkHeading : const Color(0xff481b94),
        textStyle: const TextStyle(
          letterSpacing: 0,
          fontVariations: [FontVariation('wght', 600)],
          fontSize: 15,
          height: 22 / 15,
        ),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
  }
}
