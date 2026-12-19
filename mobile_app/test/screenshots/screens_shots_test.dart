// ignore_for_file: unused_element
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/core/design_system/sk_color_scheme.dart';
import 'package:star_kids_mobile/core/design_system/sk_design_tokens.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package.dart';
import 'package:star_kids_mobile/features/birthdays/domain/birthday_package_repository.dart';
import 'package:star_kids_mobile/features/birthdays/presentation/pages/birthdays_page.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';

import '../helpers/test_app_harness.dart';
import 'shot_support.dart';

class _Packages implements BirthdayPackageRepository {
  _Packages(this.items);
  final List<BirthdayPackage> items;
  @override
  Future<List<BirthdayPackage>> listPackages({String? branchId}) async => items;
  @override
  Future<BirthdayPackage?> getPackageById(String packageId) async => null;
}

// Illustrative fixtures for screenshots only (never shipped, not catalog data).
const _fixture = [
  BirthdayPackage(
    id: 'p1',
    name: 'Праздник без хлопот',
    priceLabel: 'от 12 000 ₸',
    guestLabel: 'до 10 детей',
    description: 'Игровая зона, ведущий и столик в кафе.',
    highlights: ['Игровая зона', 'Ведущий', 'Столик в кафе'],
    imagePath: 'assets/images/birthday_hero.jpg',
    isFeatured: true,
  ),
  BirthdayPackage(
    id: 'p2',
    name: 'Большой праздник для всей компании и гостей',
    priceLabel: 'от 25 000 ₸',
    guestLabel: 'до 20 детей',
    description:
        'Расширенная программа, отдельная комната, торт и угощения для именинника.',
    highlights: ['Отдельная комната', 'Торт'],
    imagePath: 'assets/images/birthday_hero.jpg',
  ),
];

Future<void> _pump(WidgetTester tester, Widget page,
    {Size size = const Size(390, 844)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    buildTestApp(child: RepaintBoundary(key: shotKey, child: page)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadShotFonts);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await ServiceRegistry.selectedBranchController.selectBranch(
      defaultBranchId,
      selectedBranch: getBranchById(defaultBranchId),
    );
  });

  testWidgets('birthdays loaded', (tester) async {
    await _pump(tester, BirthdaysPage(packageRepository: _Packages(_fixture)));
    await shot(tester, 'birthdays');
  });
  testWidgets('birthdays empty', (tester) async {
    await _pump(tester, BirthdaysPage(packageRepository: _Packages(const [])));
    await shot(tester, 'birthdays_empty');
  });
  kazakhGlyphs();
  testWidgets('birthdays large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester, BirthdaysPage(packageRepository: _Packages(_fixture)));
    await shot(tester, 'birthdays_text160');
  });
}

void kazakhGlyphs() {
  testWidgets('kazakh glyphs', (tester) async {
    await _pump(
      tester,
      Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Әә Іі Ңң Ғғ Үү Ұұ Ққ Өө Һһ',
                  style: SKTextStyles.d2.copyWith(color: SKColors.grape800)),
              Text('Туған күнге өтінім қалдыру',
                  style: SKTextStyles.button.copyWith(fontSize: 24)),
              Text('Әкімшілік ұйымдастырушы: ғажайып қызық',
                  style: SKTextStyles.bodyL),
            ],
          ),
        ),
      ),
    );
    await shot(tester, 'kk_glyphs');
  });
}
