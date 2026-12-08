import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/profile/domain/customer_qr.dart';
import 'package:star_kids_mobile/features/profile/domain/customer_qr_repository.dart';
import 'package:star_kids_mobile/features/profile/presentation/pages/customer_qr_page.dart';

import '../../../../helpers/test_app_harness.dart';

class _FakeQrRepository implements CustomerQrRepository {
  @override
  Future<Result<CustomerQr>> fetchCustomerQr() async => Success(
        CustomerQr(
          qrPayload: 'qa-payload',
          expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 10)),
        ),
      );
}

void main() {
  testWidgets('customer QR page has a visible back button that pops it',
      (tester) async {
    await tester.pumpWidget(
      buildTestApp(
        child: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      CustomerQrPage(repository: _FakeQrRepository()),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CustomerQrPage), findsOneWidget);

    await tester.tap(find.byTooltip('Назад'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CustomerQrPage), findsNothing);
  });
}
