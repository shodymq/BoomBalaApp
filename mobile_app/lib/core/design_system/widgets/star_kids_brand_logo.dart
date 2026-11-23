import 'dart:math' as math;

import 'package:flutter/material.dart';

class StarKidsBrandLogo extends StatelessWidget {
  const StarKidsBrandLogo({
    super.key,
    this.logoSize = 96,
    this.maxRelativeSize = 0.32,
    this.padding = 6,
  });

  final double logoSize;
  final double maxRelativeSize;
  final double padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final shortestSide = constraints.biggest.shortestSide;
        final resolvedLogoSize = shortestSide.isFinite
            ? math.min(logoSize, shortestSide * maxRelativeSize)
            : logoSize;

        return DecoratedBox(
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x2E290D5C),
                blurRadius: 18,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.all(padding),
            child: ClipOval(
              child: SizedBox(
                width: resolvedLogoSize,
                height: resolvedLogoSize,
                child: Padding(
                  padding: EdgeInsets.all(resolvedLogoSize * 0.08),
                  child: Image.asset(
                    'assets/brand/logo.webp',
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
