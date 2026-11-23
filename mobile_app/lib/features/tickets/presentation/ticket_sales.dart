import 'package:flutter/material.dart';

import '../../../app/config/app_environment.dart';
import '../../../core/l10n/app_l10n.dart';
import 'sheets/ticket_prices_sheet.dart';
import 'sheets/ticket_purchase_flow_sheet.dart';

/// Single switch for ticket sales UI. With online payments off (release V1)
/// every "buy" entry point becomes "prices and box office": information only,
/// no checkout, no payment request.
abstract final class TicketSales {
  static bool get online => AppEnvironment.onlinePaymentsEnabled;

  static String ctaLabel(BuildContext context, {bool another = false}) {
    final l = AppL10n.of(context);
    if (online) {
      return another
          ? l.t('Купить ещё билет', 'Тағы билет сатып алу')
          : l.t('Купить билет', 'Билет сатып алу');
    }
    return l.t('Цены и касса', 'Бағалар және касса');
  }

  /// Returns true only when a purchase was completed (never when offline).
  static Future<bool> open(BuildContext context) async {
    if (online) return showTicketPurchaseFlowSheet(context);
    await showTicketPricesSheet(context);
    return false;
  }
}
