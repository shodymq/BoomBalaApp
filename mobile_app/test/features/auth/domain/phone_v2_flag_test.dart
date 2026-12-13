import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/config/app_environment.dart';

void main() {
  tearDown(() => AppEnvironment.phonePasswordV2TestOverride = null);

  test('Auth V2 phone+password is OFF by default', () {
    expect(AppEnvironment.phonePasswordV2Enabled, isFalse);
  });

  test('test override can turn it on and back off', () {
    AppEnvironment.phonePasswordV2TestOverride = true;
    expect(AppEnvironment.phonePasswordV2Enabled, isTrue);
    AppEnvironment.phonePasswordV2TestOverride = null;
    expect(AppEnvironment.phonePasswordV2Enabled, isFalse);
  });
}
