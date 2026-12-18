import 'package:evolua_frontend/core/private_core/private_binding_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  final a = List.filled(64, 'a').join();
  final b = List.filled(64, 'b').join();

  test('disabled by default', () async {
    await expectLater(const PrivateBindingStore().read(), throwsUnsupportedError);
  });

  test('persists and restores one profile without replacing it', () async {
    const store = PrivateBindingStore(enabled: true);
    expect(await store.read(), isNull);
    await store.publish(a);
    expect(await const PrivateBindingStore(enabled: true).read(), a);
    await store.publish(a);
    await expectLater(store.publish(b), throwsStateError);
    expect(await store.read(), a);
  });

  test('rejects malformed profile and malformed persisted pointer', () async {
    const store = PrivateBindingStore(enabled: true);
    await expectLater(store.publish('bad'), throwsArgumentError);
    await const FlutterSecureStorage().write(
      key: 'evolua.private.binding.v1', value: 'bad',
    );
    await expectLater(store.read(), throwsStateError);
  });
}
