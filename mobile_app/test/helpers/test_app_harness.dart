import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:star_kids_mobile/app/router/app_router.dart';
import 'package:star_kids_mobile/app/theme/app_theme.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_theme.dart';

Widget buildTestApp({
  required Widget child,
  Locale locale = const Locale('ru'),
}) {
  // Fonts are bundled under google_fonts/; never hit the network in tests.
  GoogleFonts.config.allowRuntimeFetching = false;
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    onGenerateRoute: AppRouter.onGenerateRoute,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    locale: locale,
    supportedLocales: const [
      Locale('ru'),
      Locale('kk'),
    ],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, appChild) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return SKTheme(
        dark: isDark,
        colors: isDark ? SKColorScheme.dark() : SKColorScheme.light(),
        child: appChild!,
      );
    },
    home: child,
  );
}
