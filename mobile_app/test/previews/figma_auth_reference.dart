import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:star_kids_mobile/core/figma/figma_screen.dart';

class FigmaAuthReference extends StatefulWidget {
  const FigmaAuthReference({
    super.key,
    required this.frame,
    required this.onBack,
    required this.onTickets,
  });

  final int frame;
  final VoidCallback onBack;
  final VoidCallback onTickets;

  @override
  State<FigmaAuthReference> createState() => _FigmaAuthReferenceState();
}

class _FigmaAuthReferenceState extends State<FigmaAuthReference> {
  late int _frame = widget.frame;

  static const _photos = [
    [1, 2, 3, 4, 5, 6],
    [2, 3, 7, 4, 5, 1],
    [3, 4, 5, 8, 1, 2],
  ];
  static const _tiles = [
    Rect.fromLTWH(-32, -36, 146, 301),
    Rect.fromLTWH(-32, 273, 146, 263),
    Rect.fromLTWH(122, -36, 146, 228),
    Rect.fromLTWH(122, 200, 146, 336),
    Rect.fromLTWH(276, -36, 146, 271),
    Rect.fromLTWH(276, 243, 146, 293),
  ];
  static const _titles = [
    'Детство на максимум',
    'Больше времени вместе',
    'Праздники, которые помнят',
  ];

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onBack
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: figmaBackground,
            body: Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: 390,
                  height: 844,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: _frame == 3 ? _ticket() : _onboarding(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _onboarding() => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xff8f42ff), Color(0xff5a1fc8), Color(0xff2b0d66)],
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              left: 0,
              top: 0,
              width: 390,
              height: 500,
              child: Stack(
                children: [
                  for (var i = 0; i < _tiles.length; i++)
                    Positioned.fromRect(
                      rect: _tiles[i],
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x591a0650),
                              offset: Offset(0, 6),
                              blurRadius: 14,
                              spreadRadius: -2,
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(
                            'assets/images/figma_review_photo_${_photos[_frame][i]}.png',
                            fit: BoxFit.cover,
                            excludeFromSemantics: true,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const Positioned(
              left: 0,
              right: 0,
              top: 380,
              height: 140,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x0035127a), Color(0xff35127a)],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              top: 532,
              child: Text(
                _titles[_frame],
                textAlign: TextAlign.center,
                style: figmaText(
                    _frame == 2 ? 26 : 28, _frame == 2 ? 35 : 34, Colors.white),
              ),
            ),
            for (var i = 0; i < 3; i++)
              Positioned(
                top: 688,
                left: 168 + 20.0 * i,
                child: Container(
                  width: i == _frame ? 18 : 6,
                  height: 5,
                  decoration: BoxDecoration(
                    color: i == _frame
                        ? const Color(0xff481b94)
                        : const Color(0xffe4e4e7),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FigmaFooter(
                floating: true,
                bottomPadding: 46,
                label: _frame == 2 ? 'Начать' : 'Далее',
                onPressed: () {
                  if (_frame == 2) {
                    widget.onBack();
                  } else {
                    setState(() => _frame++);
                  }
                },
              ),
            ),
          ],
        ),
      );

  Widget _ticket() => Stack(
        children: [
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 118,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                ),
                borderRadius:
                    BorderRadius.vertical(bottom: Radius.circular(32)),
                boxShadow: [
                  BoxShadow(
                      color: Color(0x403a1380),
                      offset: Offset(0, 6),
                      blurRadius: 16,
                      spreadRadius: -4),
                ],
              ),
            ),
          ),
          Positioned(
            top: 49,
            left: 8,
            child: IconButton(
              tooltip: 'Назад',
              onPressed: widget.onBack,
              icon: SvgPicture.asset('assets/images/figma_back.svg',
                  width: 24, height: 24),
            ),
          ),
          Positioned(
            top: 57,
            left: 55,
            child:
                Text('Билет для входа', style: figmaText(23, 29, Colors.white)),
          ),
          Positioned(
            top: 150,
            left: 45,
            width: 300,
            height: 300,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                      color: Color(0x1a481b94),
                      offset: Offset(0, 8),
                      blurRadius: 24,
                      spreadRadius: -4),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: 52,
                    left: 76,
                    width: 148,
                    height: 150,
                    child: Image.asset('assets/images/figma_review_ticket.png',
                        fit: BoxFit.contain),
                  ),
                  Positioned(
                    top: 224,
                    left: 20,
                    right: 20,
                    child: Text('QR появится после\nполучения билета',
                        textAlign: TextAlign.center,
                        style: figmaText(16, 21, figmaMuted, nunito: true)),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 488,
            left: 24,
            right: 24,
            child: Text('Пропуск в парк',
                textAlign: TextAlign.center,
                style: figmaText(25, 31, figmaInk)),
          ),
          Positioned(
            top: 534,
            left: 24,
            right: 24,
            child: Text('Действующий код выдаёт система билетов.',
                textAlign: TextAlign.center,
                style:
                    figmaText(15, 21, figmaMuted, weight: 500, nunito: true)),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: FigmaFooter(
              floating: true,
              purple: true,
              bottomPadding: 44,
              label: 'К билетам',
              onPressed: widget.onTickets,
            ),
          ),
        ],
      );
}
