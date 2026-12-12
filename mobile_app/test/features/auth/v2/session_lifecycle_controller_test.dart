import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/mobile_auth_controller.dart';

import '../../../helpers/fake_phone_password.dart';

const _phone = '+7 (701) 123-45-67';

Future<
    ({
      MobileAuthController c,
      NoopAuthRepository base,
    })> _signedIn() async {
  final base = NoopAuthRepository();
  final c = MobileAuthController(
    repository: base,
    phonePasswordRepository: FakePhonePasswordRepository(),
    recoveryHandleStore: MemoryHandleStore(),
    phonePasswordAllowed: () => true,
  );
  await c.signInWithPhonePassword(
      phone: _phone, password: 'correct horse battery');
  return (c: c, base: base);
}

class _SyncRepo extends NoopAuthRepository {
  int syncs = 0;
  Result<MobileAuthSession?> answer = const Success<MobileAuthSession?>(null);
  @override
  Future<Result<MobileAuthSession?>> syncSession(
      MobileAuthSession session) async {
    syncs++;
    return answer;
  }
}

void main() {
  test('reconcileSession runs exactly ONE sync and keeps the session offline',
      () async {
    final base = _SyncRepo();
    final c = MobileAuthController(
      repository: base,
      phonePasswordRepository: FakePhonePasswordRepository(),
      recoveryHandleStore: MemoryHandleStore(),
      phonePasswordAllowed: () => true,
    );
    await c.signInWithPhonePassword(
        phone: _phone, password: 'correct horse battery');
    base.answer = const Failure<MobileAuthSession?>('offline');
    await c.reconcileSession();
    expect(base.syncs, 1);
    expect(c.status, MobileAuthStatus.authenticated,
        reason: 'offline never destroys the session');
    expect(c.session, isNotNull);
  });

  test('adoptReplacementSession swaps the pair without a state change',
      () async {
    final m = await _signedIn();
    var notified = 0;
    m.c.addListener(() => notified++);
    final replacement = v2Session(id: 'fx-user').copyWith();
    m.c.adoptReplacementSession(replacement);
    expect(m.c.session, same(replacement));
    expect(m.c.status, MobileAuthStatus.authenticated);
    expect(notified, 1);
  });

  test('adoptReplacementSession is ignored when signed out', () async {
    final base = NoopAuthRepository();
    final c = MobileAuthController(repository: base);
    c.adoptReplacementSession(v2Session());
    expect(c.session, isNull);
    expect(c.status, isNot(MobileAuthStatus.authenticated));
  });

  test('endSession(reauthenticationRequired) goes to the Gateway with a reason',
      () async {
    final m = await _signedIn();
    await m.c.endSession(SessionEndReason.reauthenticationRequired);
    expect(m.base.cleared, isTrue);
    expect(m.c.session, isNull);
    expect(m.c.status, MobileAuthStatus.unauthenticated);
    expect(m.c.sessionEndReason, SessionEndReason.reauthenticationRequired);
  });

  test(
      'onSessionDisplaced then revoked keeps the displaced reason; ordinary 401 is expired',
      () async {
    final m = await _signedIn();
    m.c.onSessionDisplaced(m.c.session!);
    expect(m.c.sessionEndReason, SessionEndReason.displaced);
    m.c.dismissSessionDisplaced();
    expect(m.c.sessionEndReason, SessionEndReason.none);

    final m2 = await _signedIn();
    m2.c.onSessionRevoked(m2.c.session!);
    expect(m2.c.status, MobileAuthStatus.unauthenticated);
    expect(m2.c.sessionEndReason, SessionEndReason.expired);
  });

  test('a new sign-in clears the end reason', () async {
    final m = await _signedIn();
    await m.c.endSession(SessionEndReason.expired);
    await m.c.signInWithPhonePassword(
        phone: _phone, password: 'correct horse battery');
    expect(m.c.sessionEndReason, SessionEndReason.none);
  });
}
