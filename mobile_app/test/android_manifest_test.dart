import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'F-02: AndroidManifest declares UCropActivity required by image_cropper',
      () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    // Without this declaration the avatar crop step throws
    // ActivityNotFoundException on Android.
    expect(
      manifest,
      contains('android:name="com.yalantis.ucrop.UCropActivity"'),
    );
    expect(manifest, contains('@style/Ucrop.CropTheme'));
  });
}
