import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/data/secret_screen.dart';
import 'package:star_kids_mobile/core/utils/result.dart';
import 'package:star_kids_mobile/features/auth/domain/auth_state.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_repository.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_user.dart';
import 'package:star_kids_mobile/features/auth/domain/phone_password_auth.dart';
import 'package:star_kids_mobile/features/auth/domain/recovery_handle.dart';

/// Test-only fakes. Nothing here is reachable from lib/.
MobileAuthSession v2Session({
  String id = 'fx-user',
  PhoneStatus status = PhoneStatus.unverified,
}) =>
    MobileAuthSession(
      user: MobileAuthUser(id: id),
      accessToken: 'a-$id',
      refreshToken: 'r-$id',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 5, 1),
      authState: AuthState(phoneStatus: status, hasPassword: true),
    );

class FakePhonePasswordRepository implements PhonePasswordRepository {
  PhoneV2Config configResult = const PhoneV2Config(
    loginEnabled: true,
    registrationEnabled: true,
    resumeEnabled: true,
    recoveryEnabled: true,
  );
  PhonePasswordException? failWith;
  String? handleToReturn = 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5';
  Completer<void>? gate;
  Completer<void>? configGate;
  int calls = 0;
  final log = <String>[];

  /// Captured request body parts of the last `register` call.
  Map<String, Object?>? lastExtras;
  String? lastConsentVersion;

  /// Fails only the next register call (e.g. 409 `consent_outdated`).
  PhonePasswordException? registerFailOnce;

  Future<void> _enter(String what) async {
    calls++;
    log.add(what);
    if (gate != null) await gate!.future;
    if (failWith != null) throw failWith!;
  }

  @override
  Future<PhoneV2Config> config() async {
    if (configGate != null) await configGate!.future;
    if (failWith != null) throw failWith!;
    return configResult;
  }

  @override
  Future<PhonePasswordRegistration> register({
    required String phone,
    required String password,
    required String consentVersion,
    Map<String, Object?>? extras,
  }) async {
    lastConsentVersion = consentVersion;
    lastExtras = extras;
    await _enter('register:$phone');
    final once = registerFailOnce;
    if (once != null) {
      registerFailOnce = null;
      throw once;
    }
    return PhonePasswordRegistration(
      session: v2Session(),
      recoveryHandle: handleToReturn,
    );
  }

  @override
  Future<MobileAuthSession> login({
    required String phone,
    required String password,
  }) async {
    await _enter('login:$phone');
    return v2Session(status: PhoneStatus.verified);
  }

  @override
  Future<String> rotateRecoveryHandle({required String reauthProof}) async {
    await _enter('rotate');
    return handleToReturn ?? 'FX7K9M2PQ4R8T0VWXY3Z3A5B6C5';
  }

  @override
  Future<MobileAuthSession> resume({
    required String recoveryHandle,
    required String password,
  }) async {
    await _enter('resume:$recoveryHandle');
    return v2Session(status: PhoneStatus.absent);
  }
}

class MemoryHandleStore implements RecoveryHandleStore {
  final data = <String, String>{};
  @override
  Future<void> save(String userId, String handle) async =>
      data[userId] = handle;
  @override
  Future<String?> read(String userId) async => data[userId];
  @override
  Future<void> delete(String userId) async {
    data.remove(userId);
    unconfirmed.remove(userId);
  }

  final unconfirmed = <String>{};
  @override
  Future<bool> isUnconfirmed(String userId) async =>
      unconfirmed.contains(userId);
  @override
  Future<void> setUnconfirmed(String userId, bool value) async =>
      value ? unconfirmed.add(userId) : unconfirmed.remove(userId);
}

/// Minimal base repository for the controller; every other method is unused.
class NoopAuthRepository extends Fake implements MobileAuthRepository {
  bool cleared = false;
  void Function(MobileAuthSession)? onLogout;
  @override
  Future<MobileAuthSession?> restoreSession() async => null;
  @override
  Future<void> clearSession() async => cleared = true;
  @override
  Future<Result<void>> logout(MobileAuthSession session) async {
    onLogout?.call(session);
    return const Success<void>(null);
  }
}

class FakeSecretScreen implements SecretScreen {
  final events = <String>[];
  @override
  bool get canShare => true;
  @override
  Future<void> setSecure(bool secure) async => events.add('secure:$secure');
  @override
  Future<void> copySensitive(String text) async => events.add('copy');
  @override
  Future<void> share(String text) async => events.add('share');
}
