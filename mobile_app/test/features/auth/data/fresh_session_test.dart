import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';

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

MobileAuthSession _s(String r, {DateTime? exp}) => MobileAuthSession(
      user: const MobileAuthUser(id: 'u', phone: '+7'),
      phone: '+7',
      accessToken: 'acc-$r',
      refreshToken: r,
      tokenType: 'bearer',
      accessExpiresAt: exp,
      verifiedAt: DateTime(2026, 1, 1),
    );

MobileAuthSessionStorage _store(_Mem m) => MobileAuthSessionStorage(
      secureStorage: m,
      allowMemoryFallback: false,
      platformTimeout: const Duration(milliseconds: 50),
      retryDelays: const [],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('valid token: no refresh, same session', () async {
    final st = _store(_Mem());
    await st.saveSession(
        _s('r1', exp: DateTime.now().add(const Duration(minutes: 20))));
    var calls = 0;
    st.freshnessRefresher = (_) async => calls++;
    expect((await st.readFreshSession())!.refreshToken, 'r1');
    expect(calls, 0);
  });

  test('expired token: refresher runs once and the newest session is returned',
      () async {
    final st = _store(_Mem());
    await st.saveSession(
        _s('old', exp: DateTime.now().subtract(const Duration(minutes: 5))));
    var calls = 0;
    st.freshnessRefresher = (s) async {
      calls++;
      expect(s.refreshToken, 'old');
      // A refresh saves within the current epoch (like the real repository).
      await st.saveSession(
          _s('new', exp: DateTime.now().add(const Duration(minutes: 30))),
          expectedEpoch: st.epoch,
          retainOnFailure: true);
    };
    final r = await st.readFreshSession();
    expect(calls, 1);
    expect(r!.refreshToken, 'new');
  });

  test('about to expire (within margin) also refreshes', () async {
    final st = _store(_Mem());
    await st.saveSession(
        _s('old', exp: DateTime.now().add(const Duration(seconds: 20))));
    var calls = 0;
    st.freshnessRefresher = (_) async => calls++;
    await st.readFreshSession();
    expect(calls, 1);
  });

  test('refresh failure (network) falls back to the stored session', () async {
    final st = _store(_Mem());
    await st.saveSession(
        _s('old', exp: DateTime.now().subtract(const Duration(minutes: 1))));
    st.freshnessRefresher = (_) async => throw Exception('offline');
    expect((await st.readFreshSession())!.refreshToken, 'old');
  });

  test('refresh that proves the session invalid yields signed out', () async {
    final st = _store(_Mem());
    await st.saveSession(
        _s('old', exp: DateTime.now().subtract(const Duration(minutes: 1))));
    st.freshnessRefresher = (_) async => st.clearSession();
    expect(await st.readFreshSession(), isNull);
  });

  test('no refresher or unknown expiry: behaves like readSession', () async {
    final st = _store(_Mem());
    await st.saveSession(_s('r1'));
    expect((await st.readFreshSession())!.refreshToken, 'r1');
    st.freshnessRefresher = (_) async => fail('must not be called');
    expect((await st.readFreshSession())!.refreshToken, 'r1');
  });

  test('no session: null and no refresh', () async {
    final st = _store(_Mem());
    st.freshnessRefresher = (_) async => fail('must not be called');
    expect(await st.readFreshSession(), isNull);
  });
}
