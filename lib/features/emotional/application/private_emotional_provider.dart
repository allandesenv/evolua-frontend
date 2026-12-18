import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:evolua_frontend/core/private_core/private_checkin.dart';
import 'package:evolua_frontend/core/private_core/private_local_mirror.dart';
import 'package:evolua_frontend/features/auth/application/private_identity_provider.dart';

/// Explicit candidate service boundary. Never falls back to remote storage.
final privateCheckInRepositoryProvider = Provider<PrivateCheckInRepository>((ref) {
  if (!privateIdentityEnabled) {
    throw UnsupportedError('Private emotional services unavailable');
  }
  // Initialize the account and lifecycle observer before exposing the repository.
  final access = ref.watch(privateOfflineAccessProvider);
  final identity = ref.watch(privateIdentityProvider);
  return PrivateCheckInRepository(identity, authorize: () =>
      access.authorized.value && identity.unlocked.value);
});

final privateLocalMirrorProvider = Provider<PrivateLocalMirror>((ref) {
  return PrivateLocalMirror(ref.watch(privateCheckInRepositoryProvider));
});
