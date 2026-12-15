import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/main_preview.dart' as preview;

void main() {
  testWidgets('preview opens the real screens without a server',
      (tester) async {
    preview.main();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(find.text('Наш парк'), findsOneWidget);

    await tester.tap(find.text('Праздники').last);
    await tester.pumpAndSettle();
    expect(find.text('MAGIC PARTY'), findsOneWidget);

    await tester.tap(find.text('Профиль').last);
    await tester.pumpAndSettle();
    expect(find.text('Айдана Саятова'), findsOneWidget);

    await tester.tap(find.text('QR').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Мой QR'));
    await tester.pumpAndSettle();
    expect(find.byType(Scaffold), findsWidgets);
    expect(find.text('QR-код клиента недоступен.'), findsNothing);
  });
}
