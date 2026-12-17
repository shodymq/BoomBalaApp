import 'package:flutter_svg/flutter_svg.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/figma/figma_screen.dart';
import '../../../../core/l10n/app_l10n.dart';
import '../../domain/branch_option.dart';

class FigmaBranchDetails extends StatelessWidget {
  const FigmaBranchDetails({
    super.key,
    required this.branch,
    required this.loading,
    required this.onBack,
    this.mapTitle = 'Маршрут на карте',
    this.onMap,
    this.onCall,
    this.onWhatsApp,
    this.onPrices,
  });

  final BranchOption? branch;
  final bool loading;
  final VoidCallback onBack;
  final String mapTitle;
  final VoidCallback? onMap;
  final VoidCallback? onCall;
  final VoidCallback? onWhatsApp;
  final VoidCallback? onPrices;

  static const _heading = Color(0xff3a1380);
  static const _primary = Color(0xff231048);
  static const _secondary = Color(0xff6b6285);
  static const _border = Color(0xffd9ccf5);
  static const _cardShadow = BoxShadow(
    color: Color(0x17481b94),
    offset: Offset(0, 6),
    blurRadius: 16,
    spreadRadius: -2,
  );

  TextStyle _headingStyle(double size, double lineHeight, Color color) =>
      TextStyle(
        fontFamily: 'AuthRubik',
        fontSize: size,
        height: lineHeight / size,
        fontWeight: FontWeight.w400,
        fontVariations: const [FontVariation('wght', 600)],
        letterSpacing: 0,
        color: color,
      );

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final topExtra = math.max(0.0, padding.top - 44);
    final data = branch;
    final l = AppL10n.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        systemNavigationBarColor:
            figmaIsDark(context) ? figmaDarkBackground : Colors.white,
        systemNavigationBarIconBrightness:
            figmaIsDark(context) ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor:
            figmaIsDark(context) ? figmaDarkBackground : figmaBackground,
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light,
                child: SizedBox(
                  height: 300 + topExtra,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(40),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xff8a3cff), Color(0xff5a1fc8)],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 70 + topExtra,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Image.asset(
                              'assets/images/figma_branch_entrance.png',
                              width: 240,
                              height: 240,
                              fit: BoxFit.cover,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                        Positioned(
                          top: 44 + topExtra,
                          left: 8,
                          child: SizedBox(
                            width: 40,
                            height: 44,
                            child: Semantics(
                              label: 'Назад',
                              button: true,
                              onTap: onBack,
                              child: InkWell(
                                excludeFromSemantics: true,
                                onTap: onBack,
                                child: Center(
                                  child: SvgPicture.asset(
                                      'assets/images/figma_back_bold.svg',
                                      width: 24,
                                      height: 24,
                                      excludeFromSemantics: true),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: 56 + topExtra,
                          left: 56,
                          child: Text('Парк',
                              style: _headingStyle(22, 28, Colors.white)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (data == null)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                      l.t('Филиал пока недоступен',
                          'Бөлімше әзірге қолжетімсіз'),
                      style: _headingStyle(22, 28,
                          figmaIsDark(context) ? figmaDarkHeading : _heading)),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(data.name,
                          style: _headingStyle(
                              28,
                              34,
                              figmaIsDark(context)
                                  ? figmaDarkHeading
                                  : _heading)),
                      const SizedBox(height: 16),
                      _address(context, data),
                      const SizedBox(height: 14),
                      _mapCard(context),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                              width: 106,
                              child: _contact(context,
                                  l.t('Позвонить', 'Қоңырау шалу'), onCall)),
                          SizedBox(
                              width: 106,
                              child: _contact(context, 'WhatsApp', onWhatsApp)),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        bottomNavigationBar: data == null || loading
            ? null
            : Container(
                padding: EdgeInsets.fromLTRB(
                    24, 18, 24, math.max(36, padding.bottom + 2)),
                decoration: BoxDecoration(
                  color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(28)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x24481b94),
                      offset: Offset(0, -6),
                      blurRadius: 22,
                    ),
                  ],
                ),
                child: Semantics(
                  button: true,
                  enabled: onPrices != null,
                  child: GestureDetector(
                    onTap: onPrices,
                    child: Container(
                      height: 58,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xffffe066), Color(0xffffb300)],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x59ffb300),
                            offset: Offset(0, 16),
                            blurRadius: 24,
                            spreadRadius: -4,
                          ),
                          BoxShadow(
                            color: Color(0xffb86a00),
                            offset: Offset(0, 6),
                          ),
                        ],
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: const Border(
                          top: BorderSide(color: Color(0x99ffffff), width: 2),
                        ),
                      ),
                      child: Text(l.t('Посмотреть цены', 'Бағаларды көру'),
                          style:
                              _headingStyle(18, 24, const Color(0xff2a0c63))),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _address(BuildContext context, BranchOption branch) {
    return Container(
      constraints: const BoxConstraints(minHeight: 84),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [_cardShadow],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xfff1eaff),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Image.asset('assets/images/figma_branch_pin.png',
                fit: BoxFit.cover, excludeFromSemantics: true),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  branch.address.trim().isEmpty
                      ? AppL10n.of(context)
                          .t('Адрес не указан', 'Мекенжай көрсетілмеген')
                      : branch.address,
                  style: _headingStyle(18, 24, figmaColor(context, _primary)),
                ),
                if (branch.workingHours.trim().isNotEmpty)
                  Text(
                    branch.workingHours,
                    style: TextStyle(
                      fontFamily: 'AuthNunitoVariable',
                      fontSize: 13,
                      height: 1.4,
                      fontVariations: const [FontVariation('wght', 500)],
                      color: figmaColor(context, _secondary),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapCard(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [_cardShadow],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: Container(
          height: 124,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xffe6f7e9), Color(0xffcdefd4)],
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final artSize = math.min(
                140.0,
                math.max(0.0, constraints.maxWidth - 202),
              );
              return Stack(
                children: [
                  Positioned(
                    right: 6,
                    top: (124 - artSize) / 2,
                    child: Image.asset(
                      'assets/images/figma_branch_map.png',
                      width: artSize,
                      height: artSize,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                    ),
                  ),
                  Positioned(
                    left: 18,
                    top: 18,
                    child: SizedBox(
                      width: 170,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                            mapTitle == 'Маршрут на карте'
                                ? AppL10n.of(context)
                                    .t(mapTitle, 'Картадағы бағыт')
                                : (mapTitle == 'Маршрут в 2ГИС'
                                    ? AppL10n.of(context)
                                        .t(mapTitle, '2ГИС-те маршрут')
                                    : mapTitle),
                            style:
                                _headingStyle(18, 24, const Color(0xff14532d))),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    top: 64,
                    child: _outlined(
                      context,
                      AppL10n.of(context)
                          .t('Построить маршрут', 'Маршрут құру'),
                      onMap,
                      width: 178,
                      height: 44,
                      color: const Color(0xff481b94),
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

  Widget _contact(BuildContext context, String label, VoidCallback? callback) =>
      _outlined(
        context,
        label,
        callback,
        height: 48,
        color: _heading,
      );

  Widget _outlined(
    BuildContext context,
    String label,
    VoidCallback? callback, {
    required double height,
    required Color color,
    double? width,
  }) {
    return Semantics(
      button: true,
      enabled: callback != null,
      child: Material(
        color: figmaIsDark(context) ? figmaDarkSurface : Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: callback,
          child: Container(
            width: width,
            height: height,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _border, width: 1.5),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label,
                  style: _headingStyle(
                      15,
                      20,
                      callback == null
                          ? figmaColor(context, _secondary)
                          : (figmaIsDark(context) ? figmaDarkHeading : color))),
            ),
          ),
        ),
      ),
    );
  }
}
