import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('evolua/private_device_key_v1');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'seal') return Uint8List(30);
      if (call.method == 'open') throw PlatformException(code: 'DEVICE_KEY_FAILED');
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });
  test('disabled by default', () async {
    await expectLater(const PrivateDeviceKey().provision('a'), throwsUnsupportedError);
    expect(calls, isEmpty);
  });
  test('explicit provision and seal', () async {
    const key = PrivateDeviceKey(enabled: true);
    await key.provision('a');
    expect(await key.seal('a', Uint8List(1)), hasLength(30));
    expect(calls, ['provision', 'seal']);
  });
  test('open failure never provisions', () async {
    await expectLater(const PrivateDeviceKey(enabled: true).open('a', Uint8List(30)),
        throwsA(isA<PlatformException>()));
    expect(calls, ['open']);
  });
  test('invalid profile and size never invoke native', () async {
    const key = PrivateDeviceKey(enabled: true);
    await expectLater(key.provision('../a'), throwsArgumentError);
    await expectLater(key.seal('a', Uint8List(513)), throwsArgumentError);
    expect(calls, isEmpty);
  });
}
