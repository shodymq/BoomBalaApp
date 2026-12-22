import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';

import 'local_profile_fixture.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('AuthRubik')
          ..addFont(rootBundle.load('assets/figma_auth/fonts/Rubik.ttf')))
        .load();
    await (FontLoader('AuthNunitoVariable')
          ..addFont(
              rootBundle.load('assets/figma_auth/fonts/Nunito-Variable.ttf')))
        .load();
  });

  for (final language in ['ru', 'kk']) {
    for (final dark in [false, true]) {
      for (final narrow in [false, true]) {
        final variant =
            '$language-${dark ? 'dark' : 'light'}-${narrow ? '320' : '390'}';
        testWidgets('signed-in Home $variant', (tester) async {
          tester.view.physicalSize =
              narrow ? const Size(320, 640) : const Size(390, 844);
          tester.view.devicePixelRatio = 1;
          tester.view.padding = const FakeViewPadding(top: 44, bottom: 34);
          tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 34);
          final profile = ProfileController(
            profileRepository: LocalProfileRepository(),
            requestHistoryRepository: LocalRequestHistoryRepository(),
          );
          addTearDown(() {
            profile.dispose();
            tester.view.reset();
          });
          await tester.pumpWidget(RepaintBoundary(
            key: const ValueKey('home-capture'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: Locale(language),
              supportedLocales: const [Locale('ru'), Locale('kk')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              theme: ThemeData(
                  brightness: dark ? Brightness.dark : Brightness.light),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(narrow ? 1.5 : 1),
                ),
                child: child!,
              ),
              home: HomePage(
                profileController: profile,
                onOpenPrices: () {},
                bonusBalance: 200,
                onOpenBonuses: () {},
                hasUnreadNotifications: true,
                rooms: const [
                  HomeRoomItem('Roblox', 'assets/images/figma_room_roblox.png'),
                  HomeRoomItem('Ice', 'assets/images/figma_room_ice.png'),
                  HomeRoomItem('Magic', 'assets/images/figma_room_magic.png'),
                  HomeRoomItem(
                      'Rapunzel', 'assets/images/figma_room_rapunzel.png'),
                ],
                onOpenRooms: () {},
                onOpenRoom: (_) {},
                questProgress: (done: 1, total: 4),
                onOpenQuests: () {},
                onContinueBooking: () {},
                onOpenQr: () {},
              ),
            ),
          ));
          await tester.pumpAndSettle();
          const directory = String.fromEnvironment('EVIDENCE_DIR');
          if (directory.isNotEmpty) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 400)));
            await tester.pump();
            final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('home-capture')));
            await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 1);
              final bytes =
                  await image.toByteData(format: ui.ImageByteFormat.png);
              await Directory(directory).create(recursive: true);
              await File('$directory/$variant.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          final labels = language == 'kk'
              ? [
                  'Бағалар және касса',
                  'Билеттер',
                  'Мерекелер',
                  'Бөлімшелер',
                  'Акциялар',
                  'Отбасы'
                ]
              : [
                  'Цены и касса',
                  'Билеты',
                  'Праздники',
                  'Филиалы',
                  'Акции',
                  'Семья'
                ];
          for (final label in labels) {
            await tester.ensureVisible(find.text(label).first);
            expect(find.text(label), findsWidgets);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
