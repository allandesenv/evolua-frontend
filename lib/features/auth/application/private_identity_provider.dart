import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evolua_frontend/core/private_core/private_identity.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';
import 'package:evolua_frontend/core/private_core/private_binding_store.dart';
import 'package:evolua_frontend/core/private_core/private_offline_access.dart';

/// No production activation or online authentication authority.
const privateIdentityEnabled = false;

final privateIdentityProvider = Provider<PrivateIdentity>((ref) {
  return PrivateIdentity(
    device: const PrivateDeviceKey(enabled: privateIdentityEnabled),
    store: const PrivateStore(enabled: privateIdentityEnabled),
  );
});

final privateOfflineAccessProvider = Provider<PrivateOfflineAccess>((ref) {
  final access = PrivateOfflineAccess(
    bindings: const PrivateBindingStore(enabled: privateIdentityEnabled),
    identity: ref.watch(privateIdentityProvider),
    enabled: privateIdentityEnabled,
  );
  if (privateIdentityEnabled) {
    void update(AppLifecycleState? state) {
      unawaited(access.setForeground(state == AppLifecycleState.resumed)
          .catchError((Object _) {}));
    }
    final listener = AppLifecycleListener(onStateChange: update);
    update(WidgetsBinding.instance.lifecycleState);
    ref.onDispose(() {
      listener.dispose();
      update(null);
    });
  }
  return access;
});

Future<void> lockPrivateIdentity(Ref ref) async {
  if (!privateIdentityEnabled) return;
  await ref.read(privateOfflineAccessProvider).lock();
}
