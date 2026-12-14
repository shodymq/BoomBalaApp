import 'dart:convert';
import 'dart:io';

/// Contract fixtures for Auth V2 (dev/test only; never imported from lib/).
Map<String, dynamic> authV2Fixture(String name) {
  final file = File('test/fixtures/auth_v2/$name.json');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}
