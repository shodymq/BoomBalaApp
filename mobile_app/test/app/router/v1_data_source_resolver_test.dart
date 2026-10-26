import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/router/v1_data_source_resolver.dart';
import 'package:star_kids_mobile/features/v1/data/v1_api_data_source.dart';

void main() {
  test('without an explicit demo request the V1 screens read the API', () {
    expect(resolveV1DataSource(), isA<ApiV1DataSource>());
  });

  test('demo data is constructed only inside the resolver, never on a production path', () {
    // The only place allowed to create the fixture source is the resolver, behind AppEnvironment.demoDataAllowed.
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.endsWith('v1_data_source_resolver.dart')) continue;
      if (entity.path.endsWith('v1_demo_data_source.dart')) continue;
      final text = entity.readAsStringSync();
      if (text.contains('V1DemoDataSource(') || text.contains('v1_demo_fixtures.dart')) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty, reason: 'demo data referenced outside the resolver: $offenders');
  });
}
