import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';

import '../../../helpers/fake_phone_password.dart';

const _phone = '+7 (701) 123-45-67';
const _pw = 'correct horse battery';

({
  MobileAuthController c,
  FakePhonePasswordRepository repo,
  MemoryHandleStore store,
  NoopAuthRepository base,
}) _make({bool allowed = true}) {
  final repo = FakePhonePasswordRepository();
  final store = MemoryHandleStore();
  final base = NoopAuthRepository();
  final c = MobileAuthController(
    repository: base,
    phonePasswordRepository: repo,
    recoveryHandleStore: store,
    phonePasswordAllowed: () => allowed,
  );
  return (c: c, repo: repo, store: store, base: base);
}

void main() {
  group('gating', () {
    test('flag off: nothing reaches the repository', () async {
      final m = _make(allowed: false);
      expect(m.c.canPhonePassword, isFalse);
      expect(await m.c.signInWithPhonePassword(phone: _phone, password: _pw),
          isFalse);
      expect(m.repo.calls, 0);
      expect(m.c.phonePasswordError!.code, 'feature_unavailable');
    });

    test('no repository (default/release wiring): inert', () async {
      final c = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordAllowed: () => true,
      );
      expect(c.canPhonePassword, isFalse);
      expect(await c.signInWithPhonePassword(phone: _phone, password: _pw),
          isFalse);
    });
  });

  group('sign in', () {
    test('success -> authenticated (existing onboarding gate takes over)',
        () async {
      final m = _make();
      expect(await m.c.signInWithPhonePassword(phone: _phone, password: _pw),
          isTrue);
      expect(m.repo.log.single, 'login:+77011234567');
      expect(m.c.status, MobileAuthStatus.authenticated);
      expect(m.c.isAuthenticated, isTrue);
      expect(m.c.session!.authState!.phoneStatus, PhoneStatus.verified);
      expect(m.c.isBusy, isFalse);
    });

    test('double tap sends exactly one request', () async {
      final m = _make();
      m.repo.gate = Completer<void>();
      final first = m.c.signInWithPhonePassword(phone: _phone, password: _pw);
      final second = m.c.signInWithPhonePassword(phone: _phone, password: _pw);
      expect(await second, isFalse);
      expect(m.c.isBusy, isTrue);
      m.repo.gate!.complete();
      expect(await first, isTrue);
      expect(m.repo.calls, 1);
    });

    test('invalid input never reaches the network', () async {
      final m = _make();
      expect(
          await m.c
              .signInWithPhonePassword(phone: '+7 (701) 12', password: _pw),
          isFalse);
      expect(m.c.phonePasswordError!.code, 'validation_error');
      expect(
          await m.c.signInWithPhonePassword(phone: _phone, password: 'short'),
          isFalse);
      expect(m.repo.calls, 0);
      expect(m.c.status, MobileAuthStatus.unauthenticated);
    });

    test('wrong password / no account / social-only look the same', () async {
      // The server answers all three with invalid_credentials; the controller
      // must not add a distinguishing state of its own.
      final m = _make();
      m.repo.failWith =
          const PhonePasswordException('invalid_credentials', statusCode: 401);
      expect(await m.c.signInWithPhonePassword(phone: _phone, password: _pw),
          isFalse);
      final a = (m.c.phonePasswordError!.code, m.c.status, m.c.isAuthenticated);
      m.repo.failWith =
          const PhonePasswordException('invalid_credentials', statusCode: 401);
      expect(
          await m.c.signInWithPhonePassword(
              phone: '+7 (777) 000-11-22', password: _pw),
          isFalse);
      final b = (m.c.phonePasswordError!.code, m.c.status, m.c.isAuthenticated);
      expect(a, b);
      expect(m.c.errorMessage, isNull);
    });

    test('failure leaves the controller usable and clears busy', () async {
      final m = _make();
      m.repo.failWith = const PhonePasswordException('network');
      expect(await m.c.signInWithPhonePassword(phone: _phone, password: _pw),
          isFalse);
      expect(m.c.isBusy, isFalse);
      m.repo.failWith = null;
      expect(await m.c.signInWithPhonePassword(phone: _phone, password: _pw),
          isTrue);
    });

    test('rate limit keeps retryAfterSeconds', () async {
      final m = _make();
      m.repo.failWith =
          const PhonePasswordException('rate_limited', retryAfterSeconds: 42);
      await m.c.signInWithPhonePassword(phone: _phone, password: _pw);
      expect(m.c.phonePasswordError!.retryAfterSeconds, 42);
      m.c.clearPhonePasswordError();
      expect(m.c.phonePasswordError, isNull);
    });
  });

  group('unconfirmed account key survives a killed app (flag only)', () {
    test('register sets the flag; a fresh controller on the same store sees it',
        () async {
      final m = _make();
      await m.c.registerWithPhonePassword(
          phone: _phone, password: _pw, consentVersion: 'v1-test');
      expect(m.store.unconfirmed, {'fx-user'});
      // "kill": new controller, same secure storage, session restored by login
      final c2 = MobileAuthController(
        repository: NoopAuthRepository(),
        phonePasswordRepository: m.repo,
        recoveryHandleStore: m.store,
        phonePasswordAllowed: () => true,
      );
      await c2.signInWithPhonePassword(phone: _phone, password: _pw);
      await c2.refreshKeyUnconfirmed();
      expect(c2.keyUnconfirmed, isTrue);
      expect(await c2.readStoredAccountKey(), isNotNull);
      await c2.acknowledgeAccountKeySaved();
      expect(c2.keyUnconfirmed, isFalse);
      expect(m.store.unconfirmed, isEmpty);
    });

    test('confirming on the key screen clears the flag', () async {
      final m = _make();
      await m.c.registerWithPhonePassword(
          phone: _phone, password: _pw, consentVersion: 'v1-test');
      m.c.confirmRecoveryHandleSaved();
      await Future<void>.delayed(Duration.zero);
      expect(m.store.unconfirmed, isEmpty);
    });
  });

  group('register + account key', () {
    test('the app does not enter until the key is confirmed saved', () async {
      final m = _make();
      expect(
          await m.c.registerWithPhonePassword(
              phone: _phone, password: _pw, consentVersion: 'v1-test'),
          isTrue);
      expect(m.c.isAuthenticated, isFalse);
      expect(m.c.awaitingRecoveryHandleAck, isTrue);
      expect(m.c.pendingRecoveryHandle, 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5');
      expect(m.store.data['fx-user'], 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5');

      m.c.confirmRecoveryHandleSaved();
      expect(m.c.isAuthenticated, isTrue);
      expect(m.c.pendingRecoveryHandle, isNull);
      expect(m.c.status, MobileAuthStatus.authenticated);
      // The local secure copy stays after confirmation.
      expect(m.store.data['fx-user'], isNotNull);
    });

    test('credential_unavailable is neutral and keeps the user out', () async {
      final m = _make();
      m.repo.failWith = const PhonePasswordException('credential_unavailable');
      expect(
          await m.c.registerWithPhonePassword(
              phone: _phone, password: _pw, consentVersion: 'v1'),
          isFalse);
      expect(m.c.awaitingRecoveryHandleAck, isFalse);
      expect(m.c.isAuthenticated, isFalse);
    });

    test('empty consent version is refused client-side', () async {
      final m = _make();
      expect(
          await m.c.registerWithPhonePassword(
              phone: _phone, password: _pw, consentVersion: ' '),
          isFalse);
      expect(m.repo.calls, 0);
    });

    test('no handle in the response: signs in directly', () async {
      final m = _make();
      m.repo.handleToReturn = null;
      await m.c.registerWithPhonePassword(
          phone: _phone, password: _pw, consentVersion: 'v1');
      expect(m.c.isAuthenticated, isTrue);
    });

    test('logout while waiting for the ack drops the pending key', () async {
      final m = _make();
      await m.c.registerWithPhonePassword(
          phone: _phone, password: _pw, consentVersion: 'v1');
      await m.c.logout();
      expect(m.c.awaitingRecoveryHandleAck, isFalse);
      expect(m.c.pendingRecoveryHandle, isNull);
      m.c.confirmRecoveryHandleSaved();
      expect(m.c.isAuthenticated, isFalse);
    });
  });

  group('resume', () {
    test('normalizes the typed key (spaces/invisibles, case kept)', () async {
      final m = _make();
      expect(
          await m.c.resumeWithRecoveryHandle(
              recoveryHandle: ' fx7k9-m2pq4 ​r8t0v wxy3z-3a5b6 c5 ',
              password: _pw),
          isTrue);
      expect(m.repo.log.single, 'resume:FX7K9M2PQ4R8T0VWXY3Z3A5B6C5');
      expect(m.c.session!.authState!.phoneStatus, PhoneStatus.absent);
    });

    test('a key with a wrong check symbol never reaches the network', () async {
      final m = _make();
      expect(
          await m.c.resumeWithRecoveryHandle(
              recoveryHandle: 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C6', password: _pw),
          isFalse);
      expect(m.repo.calls, 0);
      expect(m.c.phonePasswordError!.code, 'validation_error');
    });

    test('blank key is refused client-side', () async {
      final m = _make();
      expect(
          await m.c
              .resumeWithRecoveryHandle(recoveryHandle: '  ​ ', password: _pw),
          isFalse);
      expect(m.repo.calls, 0);
    });
  });

  group('displaced session', () {
    test('is its own state and clears on the next sign-in step', () async {
      final m = _make();
      await m.c.signInWithPhonePassword(phone: _phone, password: _pw);
      final session = m.c.session!;
      m.c.onSessionDisplaced(session);
      m.c.onSessionRevoked(session);
      expect(m.c.sessionDisplaced, isTrue);
      expect(m.c.isAuthenticated, isFalse);
      await m.c.resumeWithRecoveryHandle(
          recoveryHandle: 'ABCD1234EFGH5678J', password: _pw);
      expect(m.c.sessionDisplaced, isFalse);
    });

    test('ignored for a session the controller does not hold', () async {
      final m = _make();
      m.c.onSessionDisplaced(v2Session(id: 'someone-else'));
      expect(m.c.sessionDisplaced, isFalse);
    });
  });

  group('sign-out before confirming the key', () {
    test('revokes the pending session on the server like any logout', () async {
      final m = _make();
      MobileAuthSession? loggedOut;
      m.base.onLogout = (s) => loggedOut = s;
      await m.c.registerWithPhonePassword(
          phone: _phone, password: _pw, consentVersion: 'v1');
      await m.c.logout();
      expect(loggedOut?.user?.id, 'fx-user');
      expect(m.base.cleared, isTrue);
    });
  });

  group('config + deletion', () {
    test('config failure fails closed', () async {
      final m = _make();
      m.repo.failWith = const PhonePasswordException('network');
      await m.c.loadPhoneV2Config();
      expect(m.c.phoneV2Config.anyFlowEnabled, isFalse);
      m.repo.failWith = null;
      await m.c.loadPhoneV2Config();
      expect(m.c.phoneV2Config.loginEnabled, isTrue);
    });

    test('account deletion removes the local account key', () async {
      final m = _make();
      await m.c.registerWithPhonePassword(
          phone: _phone, password: _pw, consentVersion: 'v1');
      m.c.confirmRecoveryHandleSaved();
      await m.c.onAccountDeleted();
      expect(m.store.data, isEmpty);
    });
  });
}
