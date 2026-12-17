import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Internal device wrapping bridge. Not an authentication decision.
final class PrivateDeviceKey {
  const PrivateDeviceKey({
    this.enabled = false,
    this.channel = const MethodChannel('evolua/private_device_key_v1'),
  });

  final bool enabled;
  final MethodChannel channel;

  void _check(String profile) {
    if (!enabled || kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw UnsupportedError('Private device key unavailable');
    }
    if (profile.length > 128 ||
        profile.isEmpty ||
        RegExp(r'[A-Za-z0-9_-]+').stringMatch(profile) != profile) {
      throw ArgumentError('Invalid private profile');
    }
  }

  Future<void> provision(String profile) async {
    _check(profile);
    await channel.invokeMethod<void>('provision', {'profile': profile});
  }

  Future<void> persist(String profile, Uint8List wrapped) async {
    _check(profile);
    if (wrapped.length < 30 || wrapped.length > 541) {
      throw ArgumentError('Invalid device envelope length');
    }
    final copy = Uint8List.fromList(wrapped);
    try {
      await channel.invokeMethod<void>('persist', {'profile': profile, 'bytes': copy});
    } finally {
      copy.fillRange(0, copy.length, 0);
    }
  }

  Future<Uint8List> read(String profile) async {
    _check(profile);
    final value = await channel.invokeMethod<Uint8List>('read', {'profile': profile});
    if (value == null || value.length < 30 || value.length > 541) {
      throw StateError('Invalid persisted envelope');
    }
    return value;
  }

  Future<Uint8List> seal(String profile, Uint8List envelope) =>
      _transform('seal', profile, envelope, 1, 512, 30, 541);

  Future<Uint8List> open(String profile, Uint8List wrapped) =>
      _transform('open', profile, wrapped, 30, 541, 1, 512);

  Future<Uint8List> _transform(String method, String profile, Uint8List input,
      int min, int max, int outMin, int outMax) async {
    _check(profile);
    if (input.length < min || input.length > max) {
      throw ArgumentError('Invalid device envelope length');
    }
    final copy = Uint8List.fromList(input);
    try {
      final output = await channel.invokeMethod<Uint8List>(
          method, {'profile': profile, 'bytes': copy});
      if (output == null || output.length < outMin || output.length > outMax) {
        throw StateError('Invalid device envelope response');
      }
      return output;
    } finally {
      copy.fillRange(0, copy.length, 0);
    }
  }
}
