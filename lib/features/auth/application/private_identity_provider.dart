import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evolua_frontend/core/private_core/private_identity.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';

/// No production activation or online authentication authority.
const privateIdentityEnabled = false;

final privateIdentityProvider = Provider<PrivateIdentity>((ref) {
  final identity = PrivateIdentity(
    device: const PrivateDeviceKey(enabled: privateIdentityEnabled),
    store: const PrivateStore(enabled: privateIdentityEnabled),
  );
  if (privateIdentityEnabled) {
    final listener = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) {
          unawaited(identity.lock().catchError((Object _) {
            // Never log private session details.
          }));
        }
      },
    );
    ref.onDispose(() {
      listener.dispose();
      unawaited(identity.lock().catchError((Object _) {}));
    });
  }
  return identity;
});

Future<void> lockPrivateIdentity(Ref ref) async {
  if (!privateIdentityEnabled) return;
  await ref.read(privateIdentityProvider).lock();
}
