import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Single enrolled profile pointer. Not proof of ownership or an online session.
/// Only publish after verified enrollment and successful database creation.
final class PrivateBindingStore {
  const PrivateBindingStore({
    FlutterSecureStorage storage = const FlutterSecureStorage(),
    this.enabled = false,
  }) : _storage = storage;

  final FlutterSecureStorage _storage;
  final bool enabled;
  static const _key = 'evolua.private.binding.v1';

  void _requireEnabled() {
    if (!enabled) throw UnsupportedError('Private binding unavailable');
  }

  static bool _valid(String value) =>
      value.length == 64 && RegExp(r'[a-f0-9]+').stringMatch(value) == value;

  Future<String?> read() async {
    _requireEnabled();
    final value = await _storage.read(key: _key);
    if (value != null && !_valid(value)) {
      throw StateError('Invalid private binding');
    }
    return value;
  }

  /// Caller must serialize enrollment and verify account generation.
  /// Never silently replace an existing profile.
  Future<void> publish(String profile) async {
    _requireEnabled();
    if (!_valid(profile)) throw ArgumentError('Invalid private binding');
    final existing = await read();
    if (existing != null && existing != profile) {
      throw StateError('Private binding already exists');
    }
    if (existing == profile) return;
    await _storage.write(key: _key, value: profile);
    if (await read() != profile) {
      throw StateError('Private binding verification failed');
    }
  }
}
