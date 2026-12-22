import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/figma/figma_failure_state.dart';
import 'package:star_kids_mobile/core/figma/figma_screen.dart';
import 'package:star_kids_mobile/core/figma/figma_splash.dart';
import 'package:star_kids_mobile/features/notifications/data/api_notification_history_repository.dart';
import 'package:star_kids_mobile/features/notifications/domain/app_notification.dart';
import 'package:star_kids_mobile/features/notifications/domain/notification_history_repository.dart';
import 'package:star_kids_mobile/features/notifications/presentation/controllers/notification_history_controller.dart';
import 'package:star_kids_mobile/features/notifications/presentation/pages/notifications_page.dart';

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

  testWidgets('splash preserves the delayed storage hint', (tester) async {
    await tester
        .pumpWidget(_app(const FigmaSplash(slowHint: 'Проверяем хранилище')));
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Проверяем хранилище'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Проверяем хранилище'), findsOneWidget);
  });

  for (final locale in ['ru', 'kk']) {
    for (final dark in [false, true]) {
      for (final offline in [false, true]) {
        final state = offline ? 'offline' : 'error';
        final variant = dark ? 'dark' : 'light';
        testWidgets('$state / $locale / $variant retries without network',
            (tester) async {
          _viewport(tester, const Size(390, 844));
          var retries = 0;
          debugDisableShadows = false;
          try {
            await tester.pumpWidget(_app(
              FigmaScreen(
                title: '',
                backgroundColor: dark ? figmaDarkBackground : figmaBackground,
                body: FigmaFailureState(
                    offline: offline, onRetry: () => retries++),
              ),
              locale: locale,
              dark: dark,
            ));
            await tester.pumpAndSettle();
            expect(
                find.text(offline
                    ? (locale == 'ru' ? 'Нет соединения' : 'Интернет жоқ')
                    : (locale == 'ru' ? 'Не удалось загрузить' : 'Жүктелмеді')),
                findsOneWidget);
            await _capture(tester, '$state-$locale-$variant');
          } finally {
            debugDisableShadows = true;
          }
          await tester
              .tap(find.text(locale == 'ru' ? 'Повторить' : 'Қайталау'));
          expect(retries, 1);
          expect(tester.takeException(), isNull);
        });

        testWidgets('$state / $locale / $variant fits narrow large text',
            (tester) async {
          _viewport(tester, const Size(320, 640));
          await tester.pumpWidget(_app(
            FigmaScreen(
              title: '',
              backgroundColor: dark ? figmaDarkBackground : figmaBackground,
              body: FigmaFailureState(offline: offline, onRetry: () {}),
            ),
            locale: locale,
            dark: dark,
            scale: 1.5,
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester
              .tap(find.text(locale == 'ru' ? 'Повторить' : 'Қайталау'));
        });
      }
    }
  }

  for (final offline in [false, true]) {
    testWidgets(
        'notifications retries ${offline ? 'offline' : 'server'} failure',
        (tester) async {
      final repository = _FailingNotifications(offline);
      final controller = NotificationHistoryController(repository: repository);
      NotificationHistoryController.clearCache();
      addTearDown(() {
        controller.dispose();
        NotificationHistoryController.clearCache();
      });
      _viewport(tester, const Size(390, 844));
      debugDisableShadows = false;
      try {
        await tester
            .pumpWidget(_app(NotificationsPage(controller: controller)));
        await tester.pumpAndSettle();
        await _capture(
            tester, 'notifications-${offline ? 'offline' : 'error'}');
      } finally {
        debugDisableShadows = true;
      }
      expect(find.text(offline ? 'Нет соединения' : 'Не удалось загрузить'),
          findsOneWidget);
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(repository.calls, 2);
      expect(find.text('Пока ничего нового'), findsOneWidget);
    });
  }

  testWidgets('server error opens support and offline only retries',
      (tester) async {
    var supports = 0;
    for (final offline in [false, true]) {
      await tester.pumpWidget(_app(
        FigmaScreen(
          title: '',
          body: FigmaFailureState(
            offline: offline,
            onRetry: () {},
            onSupport: () => supports++,
          ),
        ),
        locale: 'ru',
        dark: false,
      ));
      await tester.pumpAndSettle();
      final support = find.text('Обратиться в поддержку');
      if (offline) {
        expect(support, findsNothing);
      } else {
        await tester.tap(support);
        expect(supports, 1);
      }
    }
  });

  testWidgets('capture splash at reference size', (tester) async {
    _viewport(tester, const Size(390, 844));
    debugDisableShadows = false;
    try {
      await tester.pumpWidget(_app(const FigmaSplash()));
      await tester.pumpAndSettle();
      await _capture(tester, 'splash');
    } finally {
      debugDisableShadows = true;
    }
  });
}

class _FailingNotifications implements NotificationHistoryRepository {
  _FailingNotifications(this.offline);

  final bool offline;
  int calls = 0;

  @override
  Future<List<AppNotification>> listNotifications({
    required int limit,
    required int offset,
  }) async {
    calls++;
    if (calls > 1) return const [];
    if (offline) throw const NotificationNetworkException('offline');
    throw const NotificationApiException('server');
  }
}

void _viewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Widget _app(Widget home,
    {String locale = 'ru', bool dark = false, double scale = 1}) {
  return MaterialApp(
    locale: Locale(locale),
    supportedLocales: const [Locale('ru'), Locale('kk')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: dark ? ThemeData.dark() : ThemeData.light(),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: RepaintBoundary(key: const ValueKey('capture'), child: child!),
    ),
    home: home,
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('EVIDENCE_DIR');
  if (directory.isEmpty) return;
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('capture')),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File('$directory/$name-flutter.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
