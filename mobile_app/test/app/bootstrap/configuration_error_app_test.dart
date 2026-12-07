import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_kids_mobile/app/bootstrap/configuration_error_app.dart';

void main() {
  testWidgets('invalid release config renders an error screen, no secrets',
      (tester) async {
    final logs = <String>[];
    final root = resolveRootApp(
      validate: () => throw StateError(
        'MOBILE_CLERK_PUBLISHABLE_KEY is required in production. '
        'pk_live_SECRETVALUE',
      ),
      app: () => const Placeholder(),
      log: logs.add,
    );
    await tester.pumpWidget(root);

    expect(find.byType(ConfigurationErrorApp), findsOneWidget);
    expect(find.text('Не удалось запустить приложение'), findsOneWidget);
    expect(find.textContaining('MOBILE_CLERK'), findsNothing);
    expect(find.textContaining('pk_live'), findsNothing);
    expect(logs.single, isNot(contains('pk_live')));
    expect(logs.single, isNot(contains('MOBILE_CLERK')));
  });

  testWidgets('valid config renders the app', (tester) async {
    final root = resolveRootApp(
      validate: () {},
      app: () => const Directionality(
        textDirection: TextDirection.ltr,
        child: Text('APP'),
      ),
    );
    await tester.pumpWidget(root);
    expect(find.text('APP'), findsOneWidget);
  });
}
