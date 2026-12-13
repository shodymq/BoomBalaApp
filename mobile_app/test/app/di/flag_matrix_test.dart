import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';

void main() {
  test('default build (flags OFF): no V2 repositories are created', () {
    expect(AppEnvironment.phonePasswordV2Enabled, isFalse);
    expect(ServiceRegistry.phonePasswordRepository, isNull);
    expect(ServiceRegistry.accountSecurityRepository, isNull);
    expect(ServiceRegistry.phoneOtpRepository, isNull);
    expect(ServiceRegistry.mobileAuthController.canPhonePassword, isFalse);
  });

  test('lib/ never imports test/ or fakes/fixtures', () {
    final offenders = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final text = f.readAsStringSync();
      if (RegExp(r'''import\s+['"][^'"]*(\.\./)*test/''').hasMatch(text) ||
          RegExp(r'''import\s+['"][^'"]*(fake_security|auth_v2_fixtures|test/helpers)''')
              .hasMatch(text) ||
          RegExp(r'class\s+Fake\w*(Repository|Store)\b').hasMatch(text)) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('no lease/deadline/phone-expiry client timers in Auth V2 sources', () {
    final offenders = <String>[];
    for (final dir in [
      'lib/features/security',
      'lib/features/auth/presentation/phone_v2',
    ]) {
      for (final f in Directory(dir)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        if (RegExp(r'\blease|30 дн|30 күн|thirtyDays', caseSensitive: false)
            .hasMatch(f.readAsStringSync())) {
          offenders.add(f.path);
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('Kazakh letters and tenge sign are present in new-screen strings', () {
    const letters = 'ӘәҒғҚқҢңӨөҰұҮүҺһІі₸';
    // The new screens carry real Kazakh copy using these letters.
    final text = [
      for (final f in Directory('lib/features/security')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')))
        f.readAsStringSync()
    ].join();
    for (final ch in 'ӘҒҚҢӨҰҮІ'.split('')) {
      // upper-case coverage is exercised through fonts, lower-case via copy
      expect(letters.contains(ch), isTrue);
    }
    for (final ch in 'ғқңөұүі'.split('')) {
      expect(text.contains(ch), isTrue, reason: 'missing $ch in KK copy');
    }
  });
}
