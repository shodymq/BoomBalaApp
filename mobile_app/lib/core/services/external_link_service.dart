import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

abstract final class ExternalLinkService {
  static Future<bool> openPhone(String phone) {
    return _launchUri(Uri(scheme: 'tel', path: _normalizePhone(phone)));
  }

  static Future<bool> openWhatsApp(String phone) {
    return _launchUri(
        Uri.parse('https://wa.me/${_normalizeWhatsAppPhone(phone)}'));
  }

  static Future<bool> openMap(String url) => openUrl(url);

  /// Opens a web link that came from the server or build configuration.
  /// Only https links with a host are launched: a malformed value must not
  /// throw, and `intent:`, `file:`, `sms:` or custom-scheme links from content
  /// must never reach another app.
  static Future<bool> openUrl(String url) async {
    final uri = safeHttpsUri(url);
    if (uri == null) return false;
    return _launchUri(uri);
  }

  @visibleForTesting
  static Uri? safeHttpsUri(String url) {
    final trimmed = url.trim();
    if (RegExp(r'\s').hasMatch(trimmed)) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return uri;
  }

  static Future<bool> _launchUri(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  static String _normalizePhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.startsWith('+')) {
      return digits;
    }
    if (digits.startsWith('8')) {
      return '+7${digits.substring(1)}';
    }
    if (digits.startsWith('7')) {
      return '+$digits';
    }
    return '+$digits';
  }

  static String _normalizeWhatsAppPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('8')) {
      return '7${digits.substring(1)}';
    }
    if (digits.startsWith('7')) {
      return digits;
    }
    return '7$digits';
  }
}
