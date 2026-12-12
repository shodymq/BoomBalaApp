import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/services/external_link_service.dart';

void main() {
  group('ExternalLinkService.safeHttpsUri', () {
    test('accepts https links with a host', () {
      expect(
        ExternalLinkService.safeHttpsUri(' https://2gis.kz/shymkent '),
        isNotNull,
      );
    });

    test('rejects other schemes, hostless and malformed values', () {
      for (final value in [
        'http://example.com',
        'intent://scan/#Intent;scheme=zxing;end',
        'file:///etc/passwd',
        'sms:+77010000000',
        'javascript:alert(1)',
        'https://',
        '',
        'ht tp://bad host',
        'https://exa mple.com',
      ]) {
        expect(ExternalLinkService.safeHttpsUri(value), isNull, reason: value);
      }
    });

    test('openUrl never throws on malformed input', () async {
      expect(await ExternalLinkService.openUrl('::::'), isFalse);
      expect(await ExternalLinkService.openMap('intent://x'), isFalse);
    });
  });
}
