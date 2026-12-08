import 'package:flutter/foundation.dart';

/// Silences [debugPrint] in release builds.
///
/// Diagnostic lines interpolate push payloads, notification text and error
/// objects that can carry personal data; on Android they end up in logcat,
/// which other tools on the device or a bug report can read.
void configureReleaseLogging({bool releaseMode = kReleaseMode}) {
  if (!releaseMode) return;
  debugPrint = (String? message, {int? wrapWidth}) {};
}
