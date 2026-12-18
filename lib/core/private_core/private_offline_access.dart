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
  bool _foreground = false;

  Future<void> setForeground(bool value) async {
    _foreground = value;
    if (!value) await lock();
  }

  Future<void> unlock(String credential) async {
    if (!enabled) throw UnsupportedError('Private offline access unavailable');
    if (!_foreground) throw StateError('Private access requires foreground');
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
    await _identity.unlock(profile, credential);
    if (generation != _generation) {
      throw StateError('Private access cancelled');
    }
  }

  Future<void> lock() {
    ++_generation;
    return _identity.lock();
  }
}
