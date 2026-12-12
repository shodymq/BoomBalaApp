import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/design_system/widgets/app_text_field.dart';

import '../../helpers/test_app_harness.dart';

void main() {
  testWidgets(
      'AppTextField draws ONE frame: the inner TextField has no border '
      'or fill even though the app theme defines them', (tester) async {
    await tester.pumpWidget(buildTestApp(
        child: const Scaffold(body: AppTextField(label: 'x', hint: 'h'))));
    final d = tester.widget<TextField>(find.byType(TextField)).decoration!;
    expect(d.filled, isFalse);
    for (final b in [
      d.border,
      d.enabledBorder,
      d.focusedBorder,
      d.errorBorder,
      d.focusedErrorBorder,
      d.disabledBorder
    ]) {
      expect(b, InputBorder.none);
    }
  });
}
