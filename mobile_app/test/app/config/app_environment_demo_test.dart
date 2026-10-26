import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';

void main() {
  group('demo data gate', () {
    test('a release build never uses demo data, whatever the flag says', () {
      for (final env in ['development', 'test', 'production', '']) {
        expect(
          AppEnvironment.shouldAllowDemoData(
              releaseMode: true, requested: true, appEnv: env),
          isFalse,
          reason: 'release + $env',
        );
      }
    });

    test('demo data needs an explicit request', () {
      expect(
        AppEnvironment.shouldAllowDemoData(
            releaseMode: false, requested: false, appEnv: 'development'),
        isFalse,
      );
    });

    test('a production environment never uses demo data, even outside release mode', () {
      expect(
        AppEnvironment.shouldAllowDemoData(
            releaseMode: false, requested: true, appEnv: 'production'),
        isFalse,
      );
      expect(
        AppEnvironment.shouldAllowDemoData(
            releaseMode: false, requested: true, appEnv: 'staging'),
        isFalse,
      );
    });

    test('development and test with an explicit request may use demo data', () {
      expect(
        AppEnvironment.shouldAllowDemoData(
            releaseMode: false, requested: true, appEnv: 'development'),
        isTrue,
      );
      expect(
        AppEnvironment.shouldAllowDemoData(
            releaseMode: false, requested: true, appEnv: 'TEST'),
        isTrue,
      );
    });

    test('without the dart-define the flag is off', () {
      expect(AppEnvironment.demoDataRequested, isFalse);
      expect(AppEnvironment.demoDataAllowed, isFalse);
    });
  });
}
