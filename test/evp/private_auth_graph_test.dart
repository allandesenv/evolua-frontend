import 'package:evolua_frontend/features/auth/application/auth_controller.dart';
import 'package:evolua_frontend/features/auth/application/private_identity_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _ProbeAuth extends AuthController {
  @override
  Future<Never?> build() async => null;

  Future<void> probeLock() => lockPrivateIdentity(ref);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('enabled observer and auth lock have no circular dependency', () async {
    expect(privateIdentityEnabled, isTrue);
    final container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith(_ProbeAuth.new),
    ]);
    addTearDown(container.dispose);
    container.read(privateAuthObserverProvider);
    await container.read(authControllerProvider.future);
    await (container.read(authControllerProvider.notifier) as _ProbeAuth)
        .probeLock();
    expect(container.read(privateOfflineAccessProvider).authorized.value, isFalse);
  }, skip: !privateIdentityEnabled);
}
