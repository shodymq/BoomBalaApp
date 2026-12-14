import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_kids_mobile/features/profile/presentation/avatar_pick_flow.dart';

void main() {
  group('F-02 pickAndCropAvatar', () {
    test('crop activity failure becomes a handled failure', () async {
      final result = await pickAndCropAvatar(
        pickImagePath: () async => '/tmp/in.jpg',
        cropImagePath: (_) async => throw PlatformException(
          code: 'ActivityNotFoundException',
          message: 'Unable to find explicit activity class UCropActivity',
        ),
        readBytes: (_) async => <int>[1],
      );
      expect(result.outcome, AvatarPickOutcome.failed);
    });

    test('picker and read failures are handled', () async {
      final pickFail = await pickAndCropAvatar(
        pickImagePath: () async =>
            throw PlatformException(code: 'photo_access_denied'),
        cropImagePath: (_) async => '/tmp/out.jpg',
        readBytes: (_) async => <int>[1],
      );
      expect(pickFail.outcome, AvatarPickOutcome.failed);

      final readFail = await pickAndCropAvatar(
        pickImagePath: () async => '/tmp/in.jpg',
        cropImagePath: (_) async => '/tmp/out.jpg',
        readBytes: (_) async => throw StateError('gone'),
      );
      expect(readFail.outcome, AvatarPickOutcome.failed);
    });

    test('cancellation at either step is not an error', () async {
      final noPick = await pickAndCropAvatar(
        pickImagePath: () async => null,
        cropImagePath: (_) async => fail('crop must not run'),
        readBytes: (_) async => fail('read must not run'),
      );
      expect(noPick.outcome, AvatarPickOutcome.cancelled);

      final noCrop = await pickAndCropAvatar(
        pickImagePath: () async => '/tmp/in.jpg',
        cropImagePath: (_) async => null,
        readBytes: (_) async => fail('read must not run'),
      );
      expect(noCrop.outcome, AvatarPickOutcome.cancelled);
    });

    test('successful crop yields bytes, name and content type', () async {
      final ok = await pickAndCropAvatar(
        pickImagePath: () async => '/tmp/in.jpg',
        cropImagePath: (_) async => '/tmp/cache/out.PNG',
        readBytes: (_) async => <int>[7, 8],
      );
      expect(ok.outcome, AvatarPickOutcome.selected);
      expect(ok.bytes, <int>[7, 8]);
      expect(ok.fileName, 'out.PNG');
      expect(ok.contentType, 'image/png');
    });
  });
}
