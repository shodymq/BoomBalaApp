import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/core/storage/local_storage.dart';

void main() {
  test('F-08: clearAccountScopedData removes account data, keeps device prefs',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final storage = LocalStorage();
    await storage.savePreferredBranch('branch-1');
    await storage.saveLocale('kk');
    await storage.saveThemeMode('dark');
    await storage.savePendingPaymentId('pay-1');
    await storage.savePendingPaymentKind('ticket');
    await storage.saveTicketQrPayload('t-1', 'qr-ticket');
    await storage.savePassQrPayload('p-1', 'qr-pass');

    await storage.clearAccountScopedData();

    expect(await storage.readPendingPaymentId(), isNull);
    expect(await storage.readPendingPaymentKind(), isNull);
    expect(await storage.readTicketQrPayload('t-1'), isNull);
    expect(await storage.readPassQrPayload('p-1'), isNull);
    expect(await storage.readPreferredBranch(), 'branch-1');
    expect(await storage.readLocale(), 'kk');
    expect(await storage.readThemeMode(), 'dark');
  });
}
