import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform helpers for showing a one-time secret (the account key):
/// screenshot/recents protection, sensitive clipboard that clears itself, and
/// share. Android implements the channel; elsewhere every call is a safe no-op
/// (the Dart fallbacks below still copy and clear).
abstract interface class SecretScreen {
  Future<void> setSecure(bool secure);
  Future<void> copySensitive(String text);
  Future<void> share(String text);
  bool get canShare;
}

class PlatformSecretScreen implements SecretScreen {
  PlatformSecretScreen({this.clearAfter = const Duration(seconds: 60)});

  static const _channel = MethodChannel('kz.boombala/secret_screen');
  final Duration clearAfter;
  Timer? _clearTimer;
  String? _lastCopied;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  bool get canShare => _android;

  @override
  Future<void> setSecure(bool secure) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('setSecure', {'secure': secure});
    } on MissingPluginException {
      // Tests / unsupported host.
    } on PlatformException {
      // Best effort.
    }
  }

  @override
  Future<void> copySensitive(String text) async {
    var native = false;
    if (_android) {
      try {
        await _channel.invokeMethod<void>('copySensitive', {'text': text});
        native = true;
      } on MissingPluginException {
        // fall through
      } on PlatformException {
        // fall through
      }
    }
    if (!native) await Clipboard.setData(ClipboardData(text: text));
    _lastCopied = text;
    _clearTimer?.cancel();
    _clearTimer = Timer(clearAfter, clearNow);
  }

  /// Clears the clipboard only if it still holds what we copied.
  Future<void> clearNow() async {
    _clearTimer?.cancel();
    final mine = _lastCopied;
    _lastCopied = null;
    if (mine == null) return;
    try {
      final current = await Clipboard.getData(Clipboard.kTextPlain);
      if (current?.text != mine) return;
      if (_android) {
        try {
          await _channel.invokeMethod<void>('clearClipboard');
          return;
        } on MissingPluginException {
          // fall through
        }
      }
      await Clipboard.setData(const ClipboardData(text: ''));
    } catch (_) {
      // Best effort; never throws into the UI.
    }
  }

  @override
  Future<void> share(String text) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>('share', {'text': text});
    } on MissingPluginException {
      // ignore
    } on PlatformException {
      // ignore
    }
  }
}
