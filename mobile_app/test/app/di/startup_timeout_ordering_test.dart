import 'package:flutter_test/flutter_test.dart';

import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';

void main() {
  // M-05: each outer bound must outlast the inner one, or a slow cold-Keystore
  // restore is abandoned (and non-critical services start) before it resolves.
  test('storage read < controller restore < startup auth step', () {
    expect(kSessionRestoreTimeout, greaterThan(kSessionReadTimeout));
    expect(kAuthBootstrapStepTimeout, greaterThan(kSessionRestoreTimeout));
  });

  test('startup auth step outlasts the generic 8 s step bound', () {
    expect(kAuthBootstrapStepTimeout, greaterThan(const Duration(seconds: 8)));
  });
}
