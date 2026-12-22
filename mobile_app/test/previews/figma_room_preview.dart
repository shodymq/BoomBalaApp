import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/core/l10n/app_l10n.dart';

class PreviewRoom {
  const PreviewRoom(this.name, this.art, this.colors, this.ink, this.features);

  final String name;
  final String art;
  final List<Color> colors;
  final Color ink;
  final List<String> features;
}

const previewRooms = [
  PreviewRoom(
      'Roblox',
      'figma_room_roblox.png',
      [Color(0xff3c8cff), Color(0xff1f4fd8)],
      Color(0xff123a9e),
      ['Тематические стены Roblox', 'Длинный стол и стулья']),
  PreviewRoom(
      'Ice',
      'figma_room_ice.png',
      [Color(0xff5bd0ff), Color(0xff2a7fd6)],
      Color(0xff0e5e9c),
      ['Тематические стены', 'Длинный стол и стулья']),
  PreviewRoom(
      'Magic',
      'figma_room_magic.png',
      [Color(0xff6a5bf0), Color(0xff1e1b6e)],
      Color(0xff1e1b6e),
      ['Тематические стены', 'Длинный стол', 'Жёлтый диван']),
  PreviewRoom(
      'Rapunzel',
      'figma_room_rapunzel.png',
      [Color(0xffd58bff), Color(0xff9440d4)],
      Color(0xff6a2aa0),
      ['Тематическая стена', 'Длинный стол', 'Красные кресла']),
];

Widget _art(PreviewRoom room, double size) => Image.asset(
      'assets/images/${room.art}',
      width: size,
      height: size,
      excludeFromSemantics: true,
    );

class PreviewRoomSection extends StatefulWidget {
  const PreviewRoomSection(
      {super.key,
      required this.onOpen,
      required this.onList,
      this.detail = false});

  final ValueChanged<PreviewRoom> onOpen;
  final VoidCallback onList;
  final bool detail;

  @override
  State<PreviewRoomSection> createState() => _PreviewRoomSectionState();
}

class _PreviewRoomSectionState extends State<PreviewRoomSection> {
  PreviewRoom _selected = previewRooms.first;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            child: GestureDetector(
              onTap: widget.onList,
              child: Text(
                  widget.detail
                      ? AppL10n.of(context)
                          .t('Комната для праздника', 'Мереке бөлмесі')
                      : AppL10n.of(context).t('Комнаты', 'Бөлмелер'),
                  style: figmaText(widget.detail ? 22 : 20,
                      widget.detail ? 28 : 26, figmaColor(context, figmaInk))),
            ),
          ),
          SizedBox(height: widget.detail ? 12 : 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final room in previewRooms) ...[
                Semantics(
                  button: true,
                  selected: widget.detail && room == _selected,
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _selected = room);
                      widget.onOpen(room);
                    },
                    child: Container(
                      width: widget.detail ? 100 : 76,
                      height: widget.detail ? 128 : 104,
                      decoration: BoxDecoration(
                        color: figmaSurface(context),
                        borderRadius:
                            BorderRadius.circular(widget.detail ? 24 : 22),
                        border: widget.detail && room == _selected
                            ? Border.all(
                                color: const Color(0xff8a3cff), width: 2.5)
                            : null,
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x14481b94),
                              blurRadius: 12,
                              spreadRadius: -2,
                              offset: Offset(0, 4)),
                        ],
                      ),
                      child: Stack(children: [
                        if (widget.detail) ...[
                          Positioned(
                            top: room == previewRooms.first ? 3 : 8,
                            left: room == previewRooms.first ? 5 : 10,
                            child: _art(room, 80),
                          ),
                          Positioned(
                            top: room == previewRooms.first ? 89 : 94,
                            left: 0,
                            right: 0,
                            child: Text(room.name,
                                textAlign: TextAlign.center,
                                style: figmaText(
                                    13, 18, figmaColor(context, figmaInk),
                                    weight: 700, nunito: true)),
                          ),
                        ] else
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _art(room, 56),
                              const SizedBox(height: 6),
                              Text(room.name,
                                  style: figmaText(
                                      12, 16, figmaColor(context, figmaInk),
                                      weight: 700, nunito: true)),
                            ],
                          ),
                        if (widget.detail && room == _selected)
                          const Positioned(
                            top: 1,
                            right: 4.5,
                            child: CircleAvatar(
                                radius: 12,
                                backgroundColor: Color(0xff8a3cff),
                                child: Icon(Icons.check,
                                    size: 14, color: Colors.white)),
                          ),
                      ]),
                    ),
                  ),
                ),
                SizedBox(width: widget.detail ? 10 : 8),
              ],
            ]),
          ),
        ],
      );
}

class PreviewRoomsPage extends StatelessWidget {
  const PreviewRoomsPage(
      {super.key, required this.onBack, required this.onOpen});

  final VoidCallback onBack;
  final ValueChanged<PreviewRoom> onOpen;

  @override
  Widget build(BuildContext context) => FigmaScreen(
        title: AppL10n.of(context).t('Комнаты', 'Бөлмелер'),
        onBack: onBack,
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final room in previewRooms) ...[
              Semantics(
                button: true,
                child: GestureDetector(
                  onTap: () => onOpen(room),
                  child: Container(
                    height: 152,
                    padding: const EdgeInsets.only(left: 18),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(28),
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: _paleColors(room)),
                      boxShadow: [
                        BoxShadow(
                            color: room.ink.withValues(alpha: .2),
                            offset: const Offset(0, 8),
                            blurRadius: 20,
                            spreadRadius: -4),
                      ],
                    ),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${room.name} Room',
                              style: figmaText(22, 28, room.ink)),
                          const SizedBox(height: 4),
                          Text(
                              AppL10n.of(context).t(
                                  'Тематическая банкетная комната',
                                  'Тақырыптық банкет бөлмесі'),
                              style: figmaText(13, 18, room.ink,
                                  weight: 500, nunito: true)),
                          const SizedBox(height: 16),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                  AppL10n.of(context).t('4 часа', '4 сағат'),
                                  style: figmaText(13, 18, room.ink,
                                      weight: 700, nunito: true)),
                            ),
                          ),
                        ],
                      )),
                      _art(room, 152),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      );
}

List<Color> _paleColors(PreviewRoom room) => switch (room.name) {
      'Roblox' => const [Color(0xffe6f0ff), Color(0xffcfe0ff)],
      'Ice' => const [Color(0xffe3f6ff), Color(0xffc9ecff)],
      'Magic' => const [Color(0xffe8e6ff), Color(0xffd3cfff)],
      _ => const [Color(0xfff6e6ff), Color(0xffebcfff)],
    };

class PreviewRoomPage extends StatelessWidget {
  const PreviewRoomPage({super.key, required this.room, required this.onBack});

  final PreviewRoom room;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    return Scaffold(
      backgroundColor:
          figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
      bottomNavigationBar: Opacity(
        opacity: .55,
        child: FigmaFooter(
          label: l.t('Узнать о бронировании', 'Брондау туралы білу'),
          onPressed: null,
        ),
      ),
      body: SingleChildScrollView(
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            height: 360,
            child: Stack(children: [
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ClipRRect(
                  borderRadius:
                      const BorderRadius.vertical(bottom: Radius.circular(40)),
                  child: Container(
                    height: 300,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: room.colors),
                    ),
                  ),
                ),
              ),
              Positioned(
                  top: 90,
                  left: 0,
                  right: 0,
                  child: Center(child: _art(room, 270))),
              Positioned(
                  top: 40,
                  left: 8,
                  child: Semantics(
                    button: true,
                    label: 'Назад',
                    child: GestureDetector(
                        onTap: onBack,
                        child: SizedBox(
                          width: 40,
                          height: 44,
                          child: Center(
                              child: SvgPicture.asset(
                                  'assets/images/figma_back.svg',
                                  width: 24,
                                  height: 24,
                                  excludeFromSemantics: true)),
                        )),
                  )),
              Positioned(
                  top: 56,
                  left: 56,
                  child: Text(l.t('Комната', 'Бөлме'),
                      style: figmaText(22, 28, Colors.white))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${room.name} Room',
                  style: figmaText(30, 36,
                      figmaIsDark(context) ? figmaDarkHeading : room.ink)),
              const SizedBox(height: 4),
              Text(
                  l.t('Тематическая банкетная комната для праздника',
                      'Мерекеге арналған тақырыптық банкет бөлмесі'),
                  style: figmaText(14, 20, figmaColor(context, figmaMuted),
                      weight: 500, nunito: true)),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final text in [
                  l.t('4 часа', '4 сағат'),
                  l.t('В любом пакете', 'Кез келген пакетте'),
                  l.t('Видео', 'Бейне')
                ])
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                        color: figmaSurface(context),
                        borderRadius: BorderRadius.circular(19)),
                    child: Text(text,
                        style: figmaText(13, 18,
                            figmaIsDark(context) ? figmaDarkHeading : room.ink,
                            weight: 700, nunito: true)),
                  ),
              ]),
              const SizedBox(height: 20),
              Text(l.t('Что внутри', 'Ішінде не бар'),
                  style: figmaText(20, 26, figmaColor(context, figmaInk))),
              for (final feature in room.features)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [
                    Icon(Icons.circle, size: 12, color: room.ink),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text(feature,
                            style: figmaText(
                                15, 22, figmaColor(context, figmaInk),
                                nunito: true))),
                  ]),
                ),
              const SizedBox(height: 24),
              Text(
                  l.t('Выбор комнаты не гарантирует, что она свободна на вашу дату.',
                      'Бөлмені таңдау оның осы күні бос екеніне кепілдік бермейді.'),
                  style: figmaText(12, 16, figmaColor(context, figmaMuted),
                      weight: 500, nunito: true)),
              const SizedBox(height: 12),
              Text(
                  l.t('Видео и бронирование недоступны в локальном просмотре.',
                      'Бейне мен брондау жергілікті қарауда қолжетімсіз.'),
                  style: figmaText(14, 20, figmaColor(context, figmaMuted),
                      weight: 500, nunito: true)),
            ]),
          ),
        ]),
      ),
    );
  }
}
