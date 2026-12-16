// QA evidence for Auth V2 screens (widget-test render with a FAKE backend;
// never a real server, never real OTP). Run with:
//   flutter test test/screenshots/auth_v2_shots_test.dart \
//     --dart-define=MOBILE_PHONE_PASSWORD_V2_ENABLED=true \
//     --dart-define=SHOT_DIR=<dir> --dart-define=SHOT_TAG=v2
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';
import 'package:star_kids_mobile/features/auth/presentation/phone_v2/phone_password_flow_page.dart';

import '../helpers/fake_phone_password.dart';
import '../helpers/test_app_harness.dart';
import 'shot_support.dart';

class _Variant {
  const _Variant(this.name, this.locale, this.dark, this.size, this.scale);
  final String name;
  final Locale locale;
  final bool dark;
  final Size size;
  final double scale;
}

const _variants = [
  _Variant('ru-light-390', Locale('ru'), false, Size(390, 844), 1.0),
  _Variant('ru-dark-390', Locale('ru'), true, Size(390, 844), 1.0),
  _Variant('kk-light-390', Locale('kk'), false, Size(390, 844), 1.0),
  _Variant('kk-dark-320-x1.5', Locale('kk'), true, Size(320, 640), 1.5),
  _Variant('ru-light-320', Locale('ru'), false, Size(320, 640), 1.0),
];

void main() {
  setUpAll(loadShotFonts);

  Future<void> show(
    WidgetTester tester,
    _Variant v,
    Widget Function(MobileAuthController c, FakePhonePasswordRepository r,
            FakeSecretScreen s)
        build, {
    PhonePasswordException? failWith,
    Future<void> Function()? after,
    required String name,
  }) async {
    tester.view.physicalSize = v.size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue =
        v.dark ? Brightness.dark : Brightness.light;
    tester.platformDispatcher.textScaleFactorTestValue = v.scale;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearAllTestValues();
    });
    final repo = FakePhonePasswordRepository();
    final c = MobileAuthController(
      repository: NoopAuthRepository(),
      phonePasswordRepository: repo,
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
    await tester.pumpWidget(buildTestApp(
      locale: v.locale,
      child: RepaintBoundary(
        key: shotKey,
        child: build(c, repo, FakeSecretScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    if (failWith != null) repo.failWith = failWith;
    if (after != null) await after();
    await shot(tester, '${name}_${v.name}');
  }

  PhonePasswordFlowPage flow(
    MobileAuthController c,
    FakeSecretScreen s,
    PhoneV2Step step, {
    String phone = '+77011234567',
  }) =>
      PhonePasswordFlowPage(
        controller: c,
        consentVersion: 'v1-test',
        secretScreen: s,
        initialStep: step,
        initialPhone: phone,
      );

  for (final v in _variants) {
    testWidgets('phone entry ${v.name}', (tester) async {
      await show(
          tester, v, (c, r, s) => flow(c, s, PhoneV2Step.phone, phone: ''),
          name: '01-phone');
    });
    testWidgets('password entry ${v.name}', (tester) async {
      await show(tester, v, (c, r, s) => flow(c, s, PhoneV2Step.signIn),
          name: '02-password-entry');
    });
    testWidgets('enter password error ${v.name}', (tester) async {
      await show(
        tester,
        v,
        (c, r, s) => flow(c, s, PhoneV2Step.signIn),
        name: '03-signin-error',
        failWith: const PhonePasswordException('invalid_credentials'),
        after: () async {
          await tester.enterText(find.byKey(const ValueKey('v2-password')),
              'correct horse battery');
          await tester.pump();
          await tester.ensureVisible(
            find.byKey(const ValueKey('v2-signin-submit')),
          );
          await tester.tap(find.byKey(const ValueKey('v2-signin-submit')));
          await tester.pumpAndSettle();
        },
      );
    });
    testWidgets('create password ${v.name}', (tester) async {
      await show(
        tester,
        v,
        (c, r, s) => flow(c, s, PhoneV2Step.create),
        name: '04-create',
        after: () async {
          await tester.enterText(find.byKey(const ValueKey('v2-password')),
              'blue lemon river sky');
          await tester.tap(find.byKey(const ValueKey('v2-consent')));
          await tester.pumpAndSettle();
        },
      );
    });
    testWidgets('resume ${v.name}', (tester) async {
      await show(tester, v, (c, r, s) => flow(c, s, PhoneV2Step.resume),
          name: '05-resume');
    });
    testWidgets('password entry without recovery ${v.name}', (tester) async {
      await show(
        tester,
        v,
        (c, r, s) {
          r.configResult =
              const PhoneV2Config(loginEnabled: true, resumeEnabled: true);
          return flow(c, s, PhoneV2Step.signIn);
        },
        name: '07-password-entry-no-recovery',
      );
    });
    testWidgets('account key ${v.name}', (tester) async {
      await show(
        tester,
        v,
        (c, r, s) => AccountKeySavePage(
          handle: 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5',
          secretScreen: s,
          onConfirmed: () {},
        ),
        name: '06-account-key',
      );
    });
  }
}
