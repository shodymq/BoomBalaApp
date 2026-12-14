import 'package:flutter/foundation.dart';

enum AvatarPickOutcome { cancelled, selected, failed }

class AvatarPickResult {
  const AvatarPickResult._(
    this.outcome, {
    this.bytes,
    this.fileName,
    this.contentType,
  });

  const AvatarPickResult.cancelled() : this._(AvatarPickOutcome.cancelled);
  const AvatarPickResult.failed() : this._(AvatarPickOutcome.failed);
  const AvatarPickResult.selected({
    required List<int> bytes,
    required String fileName,
    required String contentType,
  }) : this._(
          AvatarPickOutcome.selected,
          bytes: bytes,
          fileName: fileName,
          contentType: contentType,
        );

  final AvatarPickOutcome outcome;
  final List<int>? bytes;
  final String? fileName;
  final String? contentType;
}

/// Picks, crops and reads an avatar image.
///
/// F-02: any platform failure (missing crop activity, revoked photo access,
/// unreadable file) becomes [AvatarPickOutcome.failed] instead of an
/// unhandled exception. Paths are never logged.
Future<AvatarPickResult> pickAndCropAvatar({
  required Future<String?> Function() pickImagePath,
  required Future<String?> Function(String sourcePath) cropImagePath,
  required Future<List<int>> Function(String path) readBytes,
}) async {
  try {
    final picked = await pickImagePath();
    if (picked == null) return const AvatarPickResult.cancelled();

    final cropped = await cropImagePath(picked);
    if (cropped == null) return const AvatarPickResult.cancelled();

    final bytes = await readBytes(cropped);
    final fileName = cropped.split('/').last;
    final ext = fileName.split('.').last.toLowerCase();
    final contentType = ext == 'png' ? 'image/png' : 'image/jpeg';
    return AvatarPickResult.selected(
      bytes: bytes,
      fileName: fileName,
      contentType: contentType,
    );
  } catch (error) {
    if (kDebugMode) {
      debugPrint('[PROFILE] avatar pick failed: ${error.runtimeType}');
    }
    return const AvatarPickResult.failed();
  }
}
