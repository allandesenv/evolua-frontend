import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evolua_frontend/core/private_core/private_identity.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';

/// No production activation or online authentication authority.
const privateIdentityEnabled = false;

final privateIdentityProvider = Provider<PrivateIdentity>((ref) {
  return PrivateIdentity(
    device: const PrivateDeviceKey(enabled: privateIdentityEnabled),
    store: const PrivateStore(enabled: privateIdentityEnabled),
  );
});

Future<void> lockPrivateIdentity(Ref ref) async {
  if (!privateIdentityEnabled) return;
  await ref.read(privateIdentityProvider).lock();
}
