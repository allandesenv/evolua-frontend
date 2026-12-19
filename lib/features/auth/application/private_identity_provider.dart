import 'dart:async';

import 'auth_controller.dart';
import 'package:evolua_frontend/core/config/app_config.dart';
import 'package:evolua_frontend/core/private_core/private_profile_id.dart';
import 'package:evolua_frontend/features/auth/domain/entities/auth_session.dart';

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
  return access;
});

/// Observe auth from a separate root; auth never depends on this observer.
final privateAuthObserverProvider = Provider<void>((ref) {
  if (privateIdentityEnabled) {
    final access = ref.watch(privateOfflineAccessProvider);
    void update(AppLifecycleState? state) {
      unawaited(access.setForeground(state == AppLifecycleState.resumed)
          .catchError((Object _) {}));
    }
    int generation = 0;
    String? resolvedSubject;
    bool resolved = false;
    Future<void> synchronize(AsyncValue<AuthSession?> next) async {
      final session = next.isLoading || next.hasError ? null : next.asData?.value;
      final subject = session?.userId;
      if (resolved && subject != null && subject == resolvedSubject &&
          access.matchesOnlineContext) {
        return;
      }
      final current = ++generation;
      resolved = false;
      resolvedSubject = null;
      await access.clearAccountContext();
      // Signed-out, loading and error states never implicitly authorize local access.
      if (subject == null || subject.isEmpty || current != generation) return;
      final profile = await derivePrivateProfileId(
          authority: AppConfig.authBaseUrl, subject: subject);
      if (current != generation) return;
      await access.setAccountContext(onlineProfile: profile);
      if (current == generation) {
        resolved = true;
        resolvedSubject = subject;
      }
    }
    ref.listen(authControllerProvider, (_, next) {
      unawaited(synchronize(next).catchError((Object _) {}));
    }, fireImmediately: true);
    final listener = AppLifecycleListener(onStateChange: update);
    update(WidgetsBinding.instance.lifecycleState);
    ref.onDispose(() {
      ++generation;
      listener.dispose();
      unawaited(access.clearAccountContext().catchError((Object _) {}));
      update(null);
    });
  }
});

Future<void> lockPrivateIdentity(Ref ref) async {
  if (!privateIdentityEnabled) return;
  await ref.read(privateOfflineAccessProvider).clearAccountContext();
}
