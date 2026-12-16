import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:star_kids_mobile/features/security/domain/account_security.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/account_deletion/data/api_account_deletion_repository.dart';
import 'package:star_kids_mobile/features/account_deletion/domain/account_deletion_repository.dart';
import 'package:star_kids_mobile/features/account_deletion/presentation/account_deletion_page.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

import '../../helpers/test_app_harness.dart';

class _Mem implements FlutterSecureStorage {
  final data = <String, String>{};
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    if (i.memberName == #write) {
      data[a[#key] as String] = a[#value] as String;
      return Future<void>.value();
    }
    if (i.memberName == #read) {
      return Future<String?>.value(data[a[#key] as String]);
    }
    if (i.memberName == #delete) {
      data.remove(a[#key] as String);
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

MobileAuthSession _session() => MobileAuthSession(
      user: const MobileAuthUser(id: 'u', phone: '+7'),
      phone: '+7',
      accessToken: 'acc',
      refreshToken: 'ref',
      tokenType: 'bearer',
      accessExpiresAt: DateTime.now().add(const Duration(minutes: 20)),
      verifiedAt: DateTime(2026, 1, 1),
    );

Future<
    ({
      ApiAccountDeletionRepository repo,
      MobileAuthSessionStorage st,
      List<http.Request> sent,
      List<int> deleted
    })> _rig(http.Response Function(http.Request) respond) async {
  SharedPreferences.setMockInitialValues({});
  final st = MobileAuthSessionStorage(
    secureStorage: _Mem(),
    allowMemoryFallback: false,
    platformTimeout: const Duration(milliseconds: 40),
    retryDelays: const [],
  );
  await st.saveSession(_session());
  final sent = <http.Request>[];
  final deleted = <int>[];
  final repo = ApiAccountDeletionRepository(
    apiClient: ApiClient(
      baseUrl: 'http://x/api',
      httpClient: MockClient((r) async {
        sent.add(r);
        return respond(r);
      }),
    ),
    sessionStorage: st,
    onDeleted: () async => deleted.add(1),
  );
  return (repo: repo, st: st, sent: sent, deleted: deleted);
}

http.Response _json(int code, Object body) =>
    http.Response(jsonEncode(body), code,
        headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ApiAccountDeletionRepository', () {
    test('success: authenticated POST, local cleanup runs once', () async {
      final r = await _rig((_) =>
          _json(200, {'status': 'deleted', 'identityDeletion': 'completed'}));
      final out = await r.repo.deleteAccount('clerk-token');
      expect(out.identityDeletionPending, isFalse);
      // Cleanup waits for the user to leave the result screen.
      expect(r.deleted, isEmpty);
      await r.repo.completeLocalCleanup();
      expect(r.deleted.length, 1);
      final req = r.sent.single;
      expect(req.url.path, endsWith('/me/account-deletion'));
      expect(req.headers['authorization'], 'Bearer acc');
      final body = jsonDecode(req.body) as Map;
      expect(body['clerkSessionToken'], 'clerk-token');
      expect(body['confirmation'], 'DELETE');
      expect(body.containsKey('appleAuthorizationCode'), isFalse);
    });

    test('Apple authorization code is sent for server-side revocation',
        () async {
      final r = await _rig((_) => _json(200, {
            'status': 'deleted',
            'identityDeletion': 'completed',
            'appleRevocation': 'revoked',
          }));
      await r.repo
          .deleteAccount('clerk-token', appleAuthorizationCode: 'apple-code');
      final body = jsonDecode(r.sent.single.body) as Map;
      expect(body['appleAuthorizationCode'], 'apple-code');
    });

    test('identity pending is reported', () async {
      final r = await _rig((_) =>
          _json(200, {'status': 'deleted', 'identityDeletion': 'pending'}));
      expect((await r.repo.deleteAccount('t')).identityDeletionPending, isTrue);
    });

    test('scheduled: session is KEPT (customer still uses what they paid for)',
        () async {
      final r = await _rig((_) => _json(200, {
            'status': 'scheduled',
            'identityDeletion': 'not_applicable',
            'appleRevocation': 'not_applicable',
            'blockers': ['valid_ticket', 'weird']
          }));
      final out = await r.repo.deleteAccount('t');
      expect(out.scheduled, isTrue);
      expect(out.blockers, [AccountDeletionBlocker.validTicket]);
      expect(r.deleted, isEmpty);
      expect(await r.st.readSession(), isNotNull);
    });

    test('apple revocation not confirmed is surfaced', () async {
      final r = await _rig((_) => _json(200, {
            'status': 'deleted',
            'identityDeletion': 'completed',
            'appleRevocation': 'not_confirmed',
            'blockers': []
          }));
      final out = await r.repo.deleteAccount('t');
      expect(out.appleRevocationUnconfirmed, isTrue);
      expect(r.deleted, isEmpty);
    });

    test('403: re-authentication failed, nothing cleared locally', () async {
      final r = await _rig((_) => _json(403, {
            'error': {'code': 'reauthentication_failed', 'message': 'x'}
          }));
      await expectLater(
        r.repo.deleteAccount('t'),
        throwsA(isA<AccountDeletionException>()
            .having((e) => e.reauthenticationFailed, 'reauth', isTrue)),
      );
      expect(r.deleted, isEmpty);
      expect(await r.st.readSession(), isNotNull);
    });

    test('409 blocked: reasons are mapped, nothing cleared', () async {
      final r = await _rig((_) => _json(409, {
            'error': {
              'code': 'account_deletion_blocked',
              'message': 'x',
              'details': [
                {'field': 'valid_ticket'},
                {'field': 'confirmed_birthday'},
                {'field': 'unknown_reason'},
              ],
            }
          }));
      await expectLater(
        r.repo.deleteAccount('t'),
        throwsA(isA<AccountDeletionException>().having(
          (e) => e.blockers,
          'blockers',
          [
            AccountDeletionBlocker.validTicket,
            AccountDeletionBlocker.confirmedBirthday
          ],
        )),
      );
      expect(r.deleted, isEmpty);
    });

    test('network failure: controlled error, nothing cleared', () async {
      final r = await _rig((_) => throw http.ClientException('offline'));
      await expectLater(
          r.repo.deleteAccount('t'), throwsA(isA<AccountDeletionException>()));
      expect(r.deleted, isEmpty);
      expect(await r.st.readSession(), isNotNull);
    });

    test('no stored session: no request is sent', () async {
      final r = await _rig((_) => _json(200, {}));
      await r.st.clearSession();
      await expectLater(
          r.repo.deleteAccount('t'), throwsA(isA<AccountDeletionException>()));
      expect(r.sent, isEmpty);
    });

    test(
        '401 expired session: refresh is attempted before the call, then 401 is controlled',
        () async {
      final r = await _rig((_) => _json(401, {}));
      await expectLater(
          r.repo.deleteAccount('t'), throwsA(isA<AccountDeletionException>()));
      expect(r.deleted, isEmpty);
    });
  });

  group('AccountDeletionPage', () {
    Future<void> pump(WidgetTester tester, AccountDeletionRepository repo,
        {Future<String> Function(BuildContext)? google,
        bool apple = false,
        String? Function()? appleCode}) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(buildTestApp(
        child: AccountDeletionPage(
          key: UniqueKey(),
          repository: repo,
          requestGoogleToken: google ?? (_) async => 'tok',
          requestAppleToken: (_) async => 'tok-apple',
          takeAppleAuthorizationCode: appleCode,
          appleAvailable: apple,
        ),
      ));
      await tester.pump();
      await tester.tap(find.text('Запросить удаление'));
      await tester.pumpAndSettle();
    }

    testWidgets('nothing happens until the checkbox is ticked', (tester) async {
      final repo = _FakeRepo();
      await pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('deletion-google')),
          warnIfMissed: false);
      await tester.pump();
      expect(repo.calls, isEmpty);
    });

    testWidgets('re-confirmation token is required and passed through',
        (tester) async {
      final repo = _FakeRepo();
      await pump(tester, repo, google: (_) async => 'fresh-clerk-token');
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-google')));
      await tester.pumpAndSettle();
      expect(repo.calls, ['fresh-clerk-token']);
      expect(find.byKey(const ValueKey('deletion-done')), findsOneWidget);
    });

    testWidgets('Apple re-confirmation sends its authorization code',
        (tester) async {
      final repo = _FakeRepo();
      await pump(tester, repo, apple: true, appleCode: () => 'apple-code');
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-apple')));
      await tester.pumpAndSettle();
      expect(repo.calls, ['tok-apple']);
      expect(repo.appleCodes, ['apple-code']);
    });

    testWidgets('Google re-confirmation sends no Apple code', (tester) async {
      final repo = _FakeRepo();
      await pump(tester, repo, apple: true, appleCode: () => 'stale-code');
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-google')));
      await tester.pumpAndSettle();
      expect(repo.appleCodes, [null]);
    });

    testWidgets('cancelled sign-in sends nothing', (tester) async {
      final repo = _FakeRepo();
      await pump(tester, repo, google: (_) async => '');
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-google')));
      await tester.pumpAndSettle();
      expect(repo.calls, isEmpty);
      expect(find.byKey(const ValueKey('deletion-error')), findsOneWidget);
    });

    testWidgets('blocked account shows the reasons and stays on the form',
        (tester) async {
      final repo = _FakeRepo(
        error: const AccountDeletionException('Сейчас аккаунт удалить нельзя.',
            blockers: [AccountDeletionBlocker.validTicket]),
      );
      await pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-google')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deletion-error')), findsOneWidget);
      expect(find.text('Сейчас аккаунт удалить нельзя.'), findsOneWidget);
      expect(find.textContaining('действующий билет'), findsOneWidget);
      expect(find.byKey(const ValueKey('deletion-done')), findsNothing);
    });

    testWidgets('scheduled outcome explains what happens and why',
        (tester) async {
      final repo = _FakeRepo(
          outcome: const AccountDeletionOutcome(
              identityDeletionPending: false,
              scheduled: true,
              blockers: [AccountDeletionBlocker.validTicket]));
      await pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-google')));
      await tester.pumpAndSettle();
      expect(find.text('Удаление запланировано'), findsOneWidget);
      expect(find.textContaining('действующий билет'), findsOneWidget);
      expect(find.text('Аккаунт удалён'), findsNothing);
    });

    testWidgets('unconfirmed Apple revocation shows manual steps',
        (tester) async {
      final repo = _FakeRepo(
          outcome: const AccountDeletionOutcome(
              identityDeletionPending: false,
              appleRevocationUnconfirmed: true));
      await pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('deletion-understood')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('deletion-google')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deletion-apple-note')), findsOneWidget);
      // The outcome stays readable; local sign-in is dropped only on "Готово".
      expect(repo.cleanups, 0);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(repo.cleanups, 1);
    });

    testWidgets('Apple button only where Apple sign-in exists', (tester) async {
      await pump(tester, _FakeRepo(), apple: false);
      expect(find.byKey(const ValueKey('deletion-apple')), findsNothing);
      await pump(tester, _FakeRepo(), apple: true);
      expect(find.byKey(const ValueKey('deletion-apple')), findsOneWidget);
    });
  });
  test('Apple re-auth is offered only on iOS with Apple sign-in enabled', () {
    expect(
      appleReauthAvailable(
          platform: TargetPlatform.iOS, appleSignInEnabled: false),
      isFalse,
    );
    expect(
      appleReauthAvailable(
          platform: TargetPlatform.android, appleSignInEnabled: true),
      isFalse,
    );
    expect(
      appleReauthAvailable(
          platform: TargetPlatform.iOS, appleSignInEnabled: true),
      isTrue,
    );
  });
}

class _FakeRepo implements AccountDeletionRepository {
  _FakeRepo({this.error, this.outcome});
  final AccountDeletionException? error;
  final AccountDeletionOutcome? outcome;
  final calls = <String>[];
  final appleCodes = <String?>[];
  var cleanups = 0;
  @override
  Future<void> completeLocalCleanup() async => cleanups++;
  @override
  Future<AccountDeletionOutcome> deleteAccountWithPhoneCode({
    required String verificationId,
    required String code,
  }) async {
    calls.add('phone:$verificationId:$code');
    if (error != null) throw error!;
    return outcome ??
        const AccountDeletionOutcome(identityDeletionPending: false);
  }

  @override
  Future<AccountDeletionOutcome> deleteAccountWithPassword(
      ReauthProof proof) async {
    calls.add('password');
    if (error != null) throw error!;
    return outcome ??
        const AccountDeletionOutcome(identityDeletionPending: false);
  }

  @override
  Future<AccountDeletionOutcome> deleteAccount(
    String clerkSessionToken, {
    String? appleAuthorizationCode,
  }) async {
    calls.add(clerkSessionToken);
    appleCodes.add(appleAuthorizationCode);
    if (error != null) throw error!;
    return outcome ??
        const AccountDeletionOutcome(identityDeletionPending: false);
  }
}
