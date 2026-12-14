import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/data/secret_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? clip;
  setUp(() {
    clip = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clip = (call.arguments as Map)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        return clip == null ? null : {'text': clip};
      }
      return null;
    });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('copy puts the key on the clipboard and clearNow wipes it', () async {
    final s = PlatformSecretScreen(clearAfter: const Duration(hours: 1));
    await s.copySensitive('KEY123');
    expect(clip, 'KEY123');
    await s.clearNow();
    expect(clip, '');
  });

  test('clearNow leaves a clipboard the user changed meanwhile', () async {
    final s = PlatformSecretScreen(clearAfter: const Duration(hours: 1));
    await s.copySensitive('KEY123');
    clip = 'something else';
    await s.clearNow();
    expect(clip, 'something else');
  });

  test('non-Android: setSecure/share are safe no-ops', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final s = PlatformSecretScreen();
      await s.setSecure(true);
      await s.share('x');
      expect(s.canShare, isFalse);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
