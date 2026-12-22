import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'figma_screen.dart';

class FigmaSplash extends StatefulWidget {
  const FigmaSplash({
    super.key,
    this.slowHint,
  });

  final String? slowHint;

  @override
  State<FigmaSplash> createState() => _FigmaSplashState();
}

class _FigmaSplashState extends State<FigmaSplash> {
  Timer? _hintTimer;
  bool _showHint = false;

  @override
  void initState() {
    super.initState();
    if (widget.slowHint != null) {
      _hintTimer = Timer(const Duration(seconds: 8), () {
        if (mounted) setState(() => _showHint = true);
      });
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xff8f42ff), Color(0xff5a1fc8), Color(0xff2b0d66)],
              stops: [0, 0.5, 1],
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth < 328
                  ? constraints.maxWidth - 48
                  : 280.0;
              final height = width * 93 / 280;
              final centerY = constraints.maxHeight * (392 / 844);
              return Stack(
                children: [
                  Positioned(
                    top: centerY - height / 2,
                    left: (constraints.maxWidth - width) / 2,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/figma_auth/logo.png',
                        width: width,
                        height: height,
                        fit: BoxFit.contain,
                        semanticLabel: 'BoomBala',
                      ),
                    ),
                  ),
                  if (_showHint && widget.slowHint != null)
                    Positioned(
                      top: centerY + height / 2 + 16,
                      left: 24,
                      right: 24,
                      child: Text(
                        widget.slowHint!,
                        key: const ValueKey('splash-slow-hint'),
                        textAlign: TextAlign.center,
                        style: figmaText(16, 22, Colors.white, nunito: true),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
