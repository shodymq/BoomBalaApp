import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/logging/error_boundaries.dart';

void main() {
  test('debug/test mode leaves the framework handlers untouched', () {
    final before = FlutterError.onError;
    configureErrorBoundaries(releaseMode: false);
    expect(FlutterError.onError, same(before));
  });

  testWidgets('release mode swaps the error widget for a neutral fallback',
      (tester) async {
    final oldHandler = FlutterError.onError;
    final oldBuilder = ErrorWidget.builder;
    addTearDown(() {
      FlutterError.onError = oldHandler;
      ErrorWidget.builder = oldBuilder;
    });
    configureErrorBoundaries(releaseMode: true);
    expect(
      ErrorWidget.builder(FlutterErrorDetails(exception: Exception('boom'))),
      isA<BuildErrorFallback>(),
    );
    await tester.pumpWidget(const BuildErrorFallback());
    expect(find.textContaining('Что-то пошло не так'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });
}
