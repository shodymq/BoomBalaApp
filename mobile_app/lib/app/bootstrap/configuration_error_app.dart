import 'package:flutter/material.dart';

/// Shown instead of the app when the build carries an invalid release
/// configuration. Before, the validation threw before runApp, so the native
/// splash stayed on screen forever.
///
/// The screen never shows the error itself: it can name keys or URLs.
class ConfigurationErrorApp extends StatelessWidget {
  const ConfigurationErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.error_outline_rounded, size: 48),
                  SizedBox(height: 16),
                  Text(
                    'Не удалось запустить приложение',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Обновите приложение из магазина. '
                    'Если ошибка повторяется, напишите нам.',
                    textAlign: TextAlign.center,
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

/// Runs [validate]; on failure returns [ConfigurationErrorApp] instead of
/// letting the exception escape before the first frame.
Widget resolveRootApp({
  required void Function() validate,
  required Widget Function() app,
  void Function(String message)? log,
}) {
  try {
    validate();
  } catch (error) {
    // Only the type: messages can contain configuration values.
    (log ?? debugPrint)(
      '[BOOT] release configuration invalid (${error.runtimeType})',
    );
    return const ConfigurationErrorApp();
  }
  return app();
}
