import 'package:star_kids_mobile/core/design_system/bb2/bb2_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BB2 light semantic tokens match Figma Foundations', () {
    const c = BB2Colors.light;
    expect(c.bgScreen.toARGB32(), 0xFFF4F2F8);
    expect(c.textPrimary.toARGB32(), 0xFF231048);
    expect(c.brandPrimary.toARGB32(), 0xFF481B94);
    expect(c.brandAccent.toARGB32(), 0xFFFFC21A);
    expect(c.textOnAccent.toARGB32(), 0xFF2A0C63);
  });

  test('BB2 text styles keep Figma sizes and line heights', () {
    expect(BB2Text.headingXL.fontSize, 32);
    expect(BB2Text.headingXL.height! * 32, closeTo(38, 0.001));
    expect(BB2Text.bodyM.height! * 14, closeTo(20, 0.001));
  });
}
