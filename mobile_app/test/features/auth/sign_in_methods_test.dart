import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:star_kids_mobile/core/api/api_client.dart';
import 'package:star_kids_mobile/features/auth/data/api_sign_in_methods_repository.dart';
import 'package:star_kids_mobile/features/auth/data/mobile_auth_session_storage.dart';
import 'package:star_kids_mobile/features/auth/domain/mobile_auth_session.dart';
import 'package:star_kids_mobile/features/auth/domain/sign_in_methods.dart';
import 'package:star_kids_mobile/features/auth/presentation/controllers/sign_in_methods_controller.dart';

const _two = {
  'identities': [
    {'id': 'i1', 'method': 'google', 'createdAt': '2026-12-08T10:00:00Z'},
    {'id': 'i2', 'method': 'apple', 'createdAt': null},
  ],
  'phone': null,
  'phoneSignIn': false,
};

class _FakeRepo implements SignInMethodsRepository {
  SignInMethods current = const SignInMethods(
    identities: [SignInIdentity(id: 'i1', method: 'google')],
  );
  String? failWith;
  int unlinkCalls = 0;

  @override
  Future<SignInMethods> list() async => current;

  @override
  Future<SignInMethods> linkClerk(String token) async {
    if (failWith != null) throw SignInMethodsException(failWith!);
    return current = SignInMethods(identities: [
      ...current.identities,
      const SignInIdentity(id: 'i2', method: 'apple'),
    ]);
  }

  @override
  Future<SignInMethods> changePhone({
    required String phone,
    required String verificationId,
    required String code,
    required String freshClerkSessionToken,
  }) async =>
      current = SignInMethods(identities: current.identities, phone: phone);

  @override
  Future<SignInMethods> unlink(String id, SignInProof proof) async {
    unlinkCalls++;
    return current = SignInMethods(
      identities: current.identities.where((i) => i.id != id).toList(),
    );
  }
}

class _Storage extends MobileAuthSessionStorage {
  _Storage(this._session);
  final MobileAuthSession _session;

  @override
  Future<MobileAuthSession?> readFreshSession() async => _session;
}

void main() {
  test('domain mirrors the last-method guard', () {
    const one =
        SignInMethods(identities: [SignInIdentity(id: 'a', method: 'google')]);
    expect(one.canUnlink('a'), isFalse);
    const withPhone = SignInMethods(
      identities: [SignInIdentity(id: 'a', method: 'google')],
      phone: '+77011234567',
      phoneSignIn: true,
    );
    expect(withPhone.canUnlink('a'), isTrue);
    expect(withPhone.canUnlink('missing'), isFalse);
  });

  test('controller links, refuses to remove the last method, reports conflicts',
      () async {
    final repo = _FakeRepo();
    final c = SignInMethodsController(repository: repo);
    await c.load();
    expect(await c.unlink('i1', const SignInProof.clerk('t')), isFalse);
    expect(c.errorCode, 'last_sign_in_method');
    expect(repo.unlinkCalls, 0);

    expect(await c.link('fresh'), isTrue);
    expect(c.methods!.has('apple'), isTrue);
    expect(await c.unlink('i1', const SignInProof.clerk('t')), isTrue);
    expect(c.methods!.identities.map((i) => i.id), ['i2']);

    expect(
      await c.changePhone(
        phone: '+77029998877',
        verificationId: 'v',
        code: '123456',
        freshClerkSessionToken: 'fresh',
      ),
      isTrue,
    );
    expect(c.methods!.phone, '+77029998877');

    repo.failWith = 'identity_belongs_to_other_account';
    expect(await c.link('fresh'), isFalse);
    expect(c.errorCode, 'identity_belongs_to_other_account');
  });

  test('repository calls the backend contract', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/unlink')) {
        return http.Response(
            jsonEncode({
              'error': {'code': 'last_sign_in_method'}
            }),
            409);
      }
      return http.Response(jsonEncode(_two), 200);
    });
    final storage = _Storage(MobileAuthSession(
      user: null,
      accessToken: 'acc',
      refreshToken: 'ref',
      tokenType: 'bearer',
      verifiedAt: DateTime(2026, 1, 1),
    ));
    final repo = ApiSignInMethodsRepository(
      apiClient: ApiClient(
          baseUrl: 'https://api.test/api/v1/mobile', httpClient: client),
      sessionStorage: storage,
    );

    final listed = await repo.list();
    expect(listed.identities.length, 2);
    expect(listed.identities.first.createdAt, isNotNull);

    await repo.linkClerk('fresh-token');
    expect(requests.last.url.path, '/api/v1/mobile/me/sign-in-methods/clerk');
    expect(
        jsonDecode(requests.last.body), {'clerkSessionToken': 'fresh-token'});
    expect(requests.last.headers['Authorization'], 'Bearer acc');

    await expectLater(
      repo.unlink(
          'i2',
          const SignInProof.phone(
              phoneVerificationId: 'v', phoneCode: '123456')),
      throwsA(isA<SignInMethodsException>()
          .having((e) => e.code, 'code', 'last_sign_in_method')),
    );
    expect(jsonDecode(requests.last.body),
        {'phoneVerificationId': 'v', 'phoneCode': '123456'});
  });
}
