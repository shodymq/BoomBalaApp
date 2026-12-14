import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/app/config/app_environment.dart';
import 'package:star_kids_mobile/app/di/service_registry.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/branches/data/branch_seed_data.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_payload.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_repository.dart';
import 'package:star_kids_mobile/features/requests/domain/birthday_request_submission.dart';
import 'package:star_kids_mobile/features/requests/presentation/models/request_page_args.dart';
import 'package:star_kids_mobile/features/requests/presentation/pages/request_page.dart';

import '../../../../helpers/test_app_harness.dart';

class _Repo implements BirthdayRequestRepository {
  final payloads = <BirthdayRequestPayload>[];
  final _gate = <Completer<Result<BirthdayRequestSubmission>>>[];

  /// Completes the oldest pending submission.
  void finish(Result<BirthdayRequestSubmission> r) =>
      _gate.removeAt(0).complete(r);

  @override
  Future<Result<BirthdayRequestSubmission>> submitBirthdayRequest(
      BirthdayRequestPayload payload) {
    payloads.add(payload);
    final c = Completer<Result<BirthdayRequestSubmission>>();
    _gate.add(c);
    return c.future;
  }
}

Future<void> _pump(WidgetTester tester, _Repo repo, {Locale? locale}) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(buildTestApp(
    locale: locale ?? const Locale('ru'),
    child: RequestPage(
      birthdayRepository: repo,
      args: const RequestPageArgs(),
    ),
  ));
  await tester.pumpAndSettle();
}

Finder _k(String k) => find.byKey(ValueKey(k));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppEnvironment.childProfilesTestOverride = false;
    await ServiceRegistry.selectedBranchController.selectBranch(
      defaultBranchId,
      selectedBranch: getBranchById(defaultBranchId),
    );
  });
  tearDown(() => AppEnvironment.childProfilesTestOverride = null);

  testWidgets(
      'validation, double-submit guard, retry keeps input, success '
      'only after the backend confirms', (tester) async {
    final repo = _Repo();
    await _pump(tester, repo);

    // Empty form: validation blocks the call.
    await tester.tap(find.text('Отправить заявку'));
    await tester.pumpAndSettle();
    expect(repo.payloads, isEmpty);
    expect(find.text('Укажите имя родителя.'), findsOneWidget);

    await tester.enterText(_k('request-name'), 'Айдана');
    await tester.enterText(_k('request-phone'), '77071234567');
    await tester.pump();

    // First tap submits; the second while pending must not.
    await tester.tap(find.text('Отправить заявку'));
    await tester.pump();
    await tester.tap(find.text('Отправить заявку'), warnIfMissed: false);
    await tester.pump();
    expect(repo.payloads, hasLength(1), reason: 'double submit blocked');
    expect(_k('birthday-request-success'), findsNothing,
        reason: 'no success before the backend answers');

    // Payload: no child, no time, real contact data.
    final p = repo.payloads.single;
    expect(p.childId, isNull);
    expect(p.name, 'Айдана');
    expect(p.phone, startsWith('+7'));
    expect(p.guestCount, greaterThan(0));
    expect(p.idempotencyKey, isNotNull);

    // Backend failure: error banner, input preserved, can retry.
    repo.finish(const Failure('Сервис временно недоступен'));
    await tester.pumpAndSettle();
    expect(find.text('Сервис временно недоступен'), findsOneWidget);
    expect(_k('birthday-request-success'), findsNothing);
    expect(find.text('Айдана'), findsOneWidget, reason: 'input preserved');

    await tester.tap(find.text('Отправить заявку'));
    await tester.pump();
    expect(repo.payloads, hasLength(2));
    expect(repo.payloads.last.idempotencyKey, p.idempotencyKey,
        reason: 'a retry reuses the idempotency key');

    // Backend confirms: only now the success view appears.
    repo.finish(Success(BirthdayRequestSubmission(
      requestId: 'lead_1',
      submittedAt: DateTime(2026, 12, 14, 12),
      nextStep: 'Менеджер свяжется с вами',
    )));
    await tester.pumpAndSettle();
    expect(_k('birthday-request-success'), findsOneWidget);
  });

  testWidgets('KK validation messages', (tester) async {
    final repo = _Repo();
    await _pump(tester, repo, locale: const Locale('kk'));
    await tester.tap(find.text('Өтінімді жіберу'));
    await tester.pumpAndSettle();
    expect(find.text('Ата-ананың атын көрсетіңіз.'), findsOneWidget);
    expect(repo.payloads, isEmpty);
  });
}
