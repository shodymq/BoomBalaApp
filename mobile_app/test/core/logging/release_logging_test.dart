import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_kids_mobile/core/logging/release_logging.dart';

void main() {
  test('release builds do not emit debugPrint output', () {
    final original = debugPrint;
    final captured = <String?>[];
    debugPrint = (String? message, {int? wrapWidth}) => captured.add(message);
    addTearDown(() => debugPrint = original);

    configureReleaseLogging(releaseMode: false);
    debugPrint('[FCM] Foreground message: Аружан — день рождения');
    expect(captured, hasLength(1));

    configureReleaseLogging(releaseMode: true);
    debugPrint('[FCM] Foreground message: Аружан — день рождения');
    expect(captured, hasLength(1));
  });
}
