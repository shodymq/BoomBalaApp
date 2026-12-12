import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_kids_mobile/features/auth/data/secure_recovery_handle_store.dart';

class _Mem implements FlutterSecureStorage {
  final data = <String, String>{};
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.namedArguments;
    switch (i.memberName) {
      case #write:
        data[a[#key] as String] = a[#value] as String;
        return Future<void>.value();
      case #read:
        return Future<String?>.value(data[a[#key] as String]);
      case #delete:
        data.remove(a[#key] as String);
        return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

void main() {
  test('stores per user id and deletes independently', () async {
    final mem = _Mem();
    final store = SecureRecoveryHandleStore(storage: mem);
    await store.save('u1', 'H1');
    await store.save('u2', 'H2');
    expect(await store.read('u1'), 'H1');
    expect(await store.read('u2'), 'H2');
    await store.delete('u1');
    expect(await store.read('u1'), isNull);
    expect(await store.read('u2'), 'H2');
    expect(mem.data.keys.every((k) => k.startsWith('recovery_handle_v1_')),
        isTrue);
  });
}
