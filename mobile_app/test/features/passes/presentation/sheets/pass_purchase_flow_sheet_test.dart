import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/children/domain/child.dart';
import 'package:star_kids_mobile/features/passes/domain/pass.dart';
import 'package:star_kids_mobile/features/passes/domain/pass_repository.dart';
import 'package:star_kids_mobile/core/payments/mobile_payment_gate.dart';
import 'package:star_kids_mobile/features/passes/presentation/sheets/pass_purchase_flow_sheet.dart';
import '../../../../helpers/test_app_harness.dart';

class _DelayedPassRepository implements PassRepository {
  _DelayedPassRepository(this.plans);

  final List<PassPlan> plans;

  @override
  Future<Result<List<PassPlan>>> listPlans({String? branchId}) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return Success(plans);
  }

  @override
  Future<Result<List<CustomerPass>>> listPasses() async =>
      const Success(<CustomerPass>[]);

  @override
  Future<Result<String>> getPassQrPayload(String passId) =>
      throw UnimplementedError();

  @override
  Future<Result<CustomerPass>> getPass(String passId) =>
      throw UnimplementedError();

  @override
  Future<Result<PassQuote>> quote({
    required String childId,
    required String passPlanId,
    required String branchId,
  }) async =>
      const Failure('Quote is not needed for this test');

  @override
  Future<Result<PassPaymentStart>> startPayment({
    required String childId,
    required String passPlanId,
    required String branchId,
    required String idempotencyKey,
  }) =>
      throw UnimplementedError();
}

const _plan = PassPlan(
  id: 'plan-1',
  name: 'Абонемент 8',
  priceTenge: 10000,
  visitLimit: 8,
  validityDays: 30,
  dailyLimit: 1,
  branchId: 'branch-1',
  isActive: true,
);

void main() {
  setUp(() => MobilePaymentGate.overrideForTests = true);
  tearDown(() => MobilePaymentGate.overrideForTests = null);

  testWidgets(
    'child dropdown shows the first child after children and plans load asynchronously',
    (tester) async {
      final children = <Child>[
        Child(
          id: 'child-1',
          name: 'Аня',
          birthDate: DateTime(2020),
          gender: ChildGender.values.first,
        ),
        Child(
          id: 'child-2',
          name: 'Бека',
          birthDate: DateTime(2021),
          gender: ChildGender.values.first,
        ),
      ];
      final childrenController = ServiceRegistry.childrenController;
      childrenController.resetForAccountChange();
      addTearDown(childrenController.resetForAccountChange);

      await tester.pumpWidget(
        buildTestApp(
          child: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showPassPurchaseFlowSheet(
                  context,
                  repository: _DelayedPassRepository(const [_plan]),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      final openSheet = tester.tap(find.text('open'));
      childrenController.hydrate(children);
      await openSheet;
      await tester.pumpAndSettle();

      expect(find.text('Аня'), findsOneWidget);
      expect(find.text('Бека'), findsNothing);
      final dropdown = tester.widget<DropdownButtonFormField<Child>>(
        find.byType(DropdownButtonFormField<Child>),
      );
      expect(dropdown.initialValue, same(children.first));
      expect(dropdown.key, const ValueKey<String?>('child-1'));
    },
  );
}
