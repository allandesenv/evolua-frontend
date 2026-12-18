import 'package:evolua_frontend/core/private_core/private_binding_store.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';
import 'package:evolua_frontend/core/private_core/private_identity.dart';
import 'package:evolua_frontend/core/private_core/private_offline_access.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  PrivateOfflineAccess access({bool enabled = true}) => PrivateOfflineAccess(
    bindings: const PrivateBindingStore(enabled: true),
    identity: PrivateIdentity(
      device: const PrivateDeviceKey(),
      store: const PrivateStore(),
    ),
    enabled: enabled,
  );

  test('disabled access rejects even in foreground', () async {
    final local = access(enabled: false);
    await local.setForeground(true);
    await expectLater(local.unlock('synthetic'), throwsUnsupportedError);
  });

  test('background and missing binding reject access', () async {
    final local = access();
    await expectLater(local.unlock('synthetic'), throwsStateError);
    await local.setForeground(true);
    await expectLater(local.unlock('synthetic'), throwsStateError);
    await local.setForeground(false);
    await expectLater(local.unlock('synthetic'), throwsStateError);
  });

  test('lock cancels queued unlock before profile lookup', () async {
    final local = access();
    await local.setForeground(true);
    final pending = local.unlock('synthetic');
    final assertion = expectLater(pending, throwsA(isA<StateError>()
        .having((error) => error.message, 'message', 'Private access cancelled')));
    await local.lock();
    await assertion;
  });

  test('background transition cancels queued unlock', () async {
    final local = access();
    await local.setForeground(true);
    final pending = local.unlock('synthetic');
    final assertion = expectLater(pending, throwsA(isA<StateError>()
        .having((error) => error.message, 'message', 'Private access cancelled')));
    await local.setForeground(false);
    await assertion;
  });
}
