import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/app.dart';

// FL-UX-02 accessibility: the fail-closed page must be usable at the smallest
// supported width and the largest text scale, in both locales and themes.
void main() {
  for (final locale in ['ru', 'kk']) {
    for (final dark in [false, true]) {
      for (final width in [320.0, 360.0, 390.0]) {
        testWidgets(
            'load-error page: ${width.toInt()}dp / 1.5x text / $locale / '
            '${dark ? 'dark' : 'light'}: no overflow, tappable actions',
            (tester) async {
          tester.view.physicalSize = Size(width, 640);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              supportedLocales: const [Locale('ru'), Locale('kk')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              themeMode: dark ? ThemeMode.dark : ThemeMode.light,
              theme: ThemeData.light(useMaterial3: true),
              darkTheme: ThemeData.dark(useMaterial3: true),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!,
              ),
              home: const OnboardingLoadErrorPage(),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          for (final key in [
            'onboarding-load-retry',
            'onboarding-load-logout'
          ]) {
            final finder = find.byKey(ValueKey(key));
            expect(finder, findsOneWidget);
            await tester.ensureVisible(finder);
            final size = tester.getSize(finder);
            expect(size.height, greaterThanOrEqualTo(40), reason: key);
          }
          expect(find.byKey(const ValueKey('onboarding-load-error')),
              findsOneWidget);
        });
      }
    }
  }
}
