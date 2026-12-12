import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Release-mode error boundaries.
///
/// Without them a widget build error paints the default grey/red error box and
/// an uncaught async error goes to the engine's default handler. Neither shows
/// anything useful to a parent, and error text may carry personal data, so
/// release builds log nothing and show a neutral fallback instead.
void configureErrorBoundaries({bool releaseMode = kReleaseMode}) {
  if (!releaseMode) return;
  FlutterError.onError = (details) {
    // Intentionally no message or stack: they can contain names or phones.
  };
  PlatformDispatcher.instance.onError = (error, stack) => true;
  ErrorWidget.builder = (details) => const BuildErrorFallback();
}

/// Neutral replacement for a widget that failed to build.
class BuildErrorFallback extends StatelessWidget {
  const BuildErrorFallback({super.key});

  @override
  Widget build(BuildContext context) {
    return const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Что-то пошло не так. Вернитесь назад и попробуйте ещё раз.\n'
            'Бірдеңе дұрыс болмады. Артқа оралып, қайталап көріңіз.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Color(0xFF5F5A55)),
          ),
        ),
      ),
    );
  }
}
