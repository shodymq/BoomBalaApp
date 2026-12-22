import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/home/presentation/pages/home_page.dart';
import 'package:star_kids_mobile/features/profile/presentation/controllers/profile_controller.dart';

import '../helpers/test_app_harness.dart';
import '../previews/local_profile_fixture.dart';
import 'shot_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);

  testWidgets('signed-in Home', (tester) async {
    final profile = ProfileController(
      profileRepository: LocalProfileRepository(),
      requestHistoryRepository: LocalRequestHistoryRepository(),
    );
    addTearDown(profile.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildTestApp(
      child: RepaintBoundary(
          key: shotKey, child: HomePage(profileController: profile)),
    ));
    await tester.pumpAndSettle();
    await shot(tester, 'home_signed_in');
  });
}
