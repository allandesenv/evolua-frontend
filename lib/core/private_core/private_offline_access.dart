import 'package:flutter/foundation.dart';

import 'private_account_verifier.dart';
import 'private_binding_store.dart';
import 'private_identity.dart';

/// Local access only. Does not create an AuthSession or grant entitlements.
/// Use a single instance per application scope.
final class PrivateOfflineAccess {
  PrivateOfflineAccess({
    required PrivateBindingStore bindings,
    required PrivateIdentity identity,
    this.enabled = false,
  }) : _bindings = bindings, _identity = identity;

  final PrivateBindingStore _bindings;
  final PrivateIdentity _identity;
  final bool enabled;
  int _generation = 0;
  final ValueNotifier<bool> _authorized = ValueNotifier(false);
  ValueListenable<bool> get authorized => _authorized;
  bool _foreground = false;
  bool _enrolling = false;
  bool _accountResolved = false;
  String? _onlineProfile;
  bool get matchesOnlineContext => _accountResolved && _onlineProfile != null;

  /// Trusted application boundary only. Null means explicitly local-only,
  /// not an unresolved or failed online authentication attempt.
  Future<void> setAccountContext({required String? onlineProfile}) {
    _accountResolved = true;
    _onlineProfile = onlineProfile;
    return lock();
  }

  Future<void> clearAccountContext() {
    _accountResolved = false;
    _onlineProfile = null;
    return lock();
  }

  Future<void> setForeground(bool value) async {
    _foreground = value;
    if (!value) await lock();
  }

  /// Explicit enrollment only. The verifier must use a trusted auth client.
  /// All account transitions must call lock before changing online identity.
  Future<void> enroll({
    required PrivateAccountVerifier verifier,
    required String accessToken,
    required String expectedSubject,
    required String credential,
  }) async {
    if (!enabled) throw UnsupportedError('Private offline access unavailable');
    if (!_foreground || _enrolling || !_accountResolved || _onlineProfile == null) {
      throw StateError('Private enrollment unavailable');
    }
    _authorized.value = false;
    _enrolling = true;
    final generation = ++_generation;
    void requireCurrent() {
      if (!_foreground || generation != _generation) {
        throw StateError('Private enrollment cancelled');
      }
    }

    try {
      await _identity.lock();
      requireCurrent();
      final existing = await _bindings.read();
      requireCurrent();
      if (existing != null) throw StateError('Private profile already enrolled');
      final profile = await verifier.verify(
        accessToken: accessToken,
        expectedSubject: expectedSubject,
      );
      requireCurrent();
      if (profile != _onlineProfile) {
        throw StateError('Private account mismatch');
      }
      await _identity.provision(profile, credential);
      requireCurrent();
      // Leave the database locked before committing the persistent pointer.
      await _identity.lock();
      requireCurrent();
      await _bindings.publish(profile);
      requireCurrent();
    } finally {
      _enrolling = false;
    }
  }

  Future<void> unlock(String credential) async {
    if (_enrolling) throw StateError('Private enrollment in progress');
    if (!enabled) throw UnsupportedError('Private offline access unavailable');
    if (!_foreground) throw StateError('Private access requires foreground');
    _authorized.value = false;
    final generation = ++_generation;
    await _identity.lock();
    if (generation != _generation) {
      throw StateError('Private access cancelled');
    }
    final profile = await _bindings.read();
    if (generation != _generation) {
      throw StateError('Private access cancelled');
    }
    if (profile == null) throw StateError('Private profile not enrolled');
    if (!_accountResolved ||
        (_onlineProfile != null && _onlineProfile != profile)) {
      throw StateError('Private account mismatch');
    }
    if (kDebugMode) debugPrint('EVP_QA ACCOUNT_BINDING_PASS');
    await _identity.unlock(profile, credential);
    if (generation != _generation) {
      throw StateError('Private access cancelled');
    }
    _authorized.value = true;
    if (kDebugMode) debugPrint('EVP_QA PRIVATE_UNLOCK_PASS');
  }

  Future<void> lock() {
    ++_generation;
    _authorized.value = false;
    return _identity.lock();
  }
}
