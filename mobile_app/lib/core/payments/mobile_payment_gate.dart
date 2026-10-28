import 'package:flutter/foundation.dart';

import '../../app/config/app_environment.dart';

/// The one switch for online ticket and pass sales. Fail-closed: while [AppEnvironment.onlinePaymentsEnabled] is false,
/// nothing may start a checkout. The repositories refuse before any request is made, and the screens hide or disable the
/// entry points. Existing tickets, QR codes, passes and prices stay available.
abstract final class MobilePaymentGate {
  static const disabledMessage =
      'Онлайн-покупка пока недоступна. Билеты и абонементы оформляются в центре Boom Bala.';

  /// Tests of the purchase flows turn payments on explicitly. Production never sets this.
  @visibleForTesting
  static bool? overrideForTests;

  static bool get checkoutAvailable => overrideForTests ?? AppEnvironment.onlinePaymentsEnabled;
}
