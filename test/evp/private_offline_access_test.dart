import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:evolua_frontend/core/private_core/private_account_verifier.dart';
import 'package:evolua_frontend/core/private_core/private_profile_id.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:evolua_frontend/core/private_core/private_binding_store.dart';
import 'package:evolua_frontend/core/private_core/private_device_key.dart';
import 'package:evolua_frontend/core/private_core/private_identity.dart';
import 'package:evolua_frontend/core/private_core/private_offline_access.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  PrivateOfflineAccess access({bool enabled = true}) => PrivateOfflineAccess(
    bindings: const PrivateBindingStore(enabled: true),
    identity: PrivateIdentity(
      device: const PrivateDeviceKey(),
      store: const PrivateStore(),
    ),
    enabled: enabled,
  );

  test('disabled access rejects even in foreground', () async {
    final local = access(enabled: false);
    await local.setForeground(true);
    await expectLater(local.unlock('synthetic'), throwsUnsupportedError);
  });

  test('background and missing binding reject access', () async {
    final local = access();
    await expectLater(local.unlock('synthetic'), throwsStateError);
    await local.setForeground(true);
    await expectLater(local.unlock('synthetic'), throwsStateError);
    await local.setForeground(false);
    await expectLater(local.unlock('synthetic'), throwsStateError);
  });

  test('lock cancels queued unlock before profile lookup', () async {
    final local = access();
    await local.setForeground(true);
    final pending = local.unlock('synthetic');
    final assertion = expectLater(pending, throwsA(isA<StateError>()
        .having((error) => error.message, 'message', 'Private access cancelled')));
    await local.lock();
    await assertion;
  });

  test('background transition cancels queued unlock', () async {
    final local = access();
    await local.setForeground(true);
    final pending = local.unlock('synthetic');
    final assertion = expectLater(pending, throwsA(isA<StateError>()
        .having((error) => error.message, 'message', 'Private access cancelled')));
    await local.setForeground(false);
    await assertion;
  });

  final profileA = List.filled(64, 'a').join();
  final profileB = List.filled(64, 'b').join();
  Matcher errorMessage(String message) => isA<StateError>()
      .having((error) => error.message, 'message', message);

  test('persisted profile denies unresolved and different accounts', () async {
    const bindings = PrivateBindingStore(enabled: true);
    await bindings.publish(profileA);
    final local = access();
    await local.setForeground(true);
    await expectLater(local.unlock('synthetic'),
        throwsA(errorMessage('Private account mismatch')));
    await local.setAccountContext(onlineProfile: profileB);
    await expectLater(local.unlock('synthetic'),
        throwsA(errorMessage('Private account mismatch')));
    await local.clearAccountContext();
    await expectLater(local.unlock('synthetic'),
        throwsA(errorMessage('Private account mismatch')));
    expect(await bindings.read(), profileA);
  });

  test('account switch cancels queued unlock', () async {
    await const PrivateBindingStore(enabled: true).publish(profileA);
    final local = access();
    await local.setForeground(true);
    await local.setAccountContext(onlineProfile: profileA);
    final pending = local.unlock('synthetic');
    final rejected = expectLater(pending,
        throwsA(errorMessage('Private access cancelled')));
    await local.setAccountContext(onlineProfile: profileB);
    await rejected;
  });

  test('enrollment requires resolved online context and foreground', () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    var requests = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests++;
      handler.resolve(Response<dynamic>(
          requestOptions: options, statusCode: 200,
          data: {'data': {'userId': 'account-a'}}));
    }));
    final verifier = PrivateAccountVerifier(dio, authority: 'synthetic-dev');
    final local = access();
    Future<void> enroll() => local.enroll(
        verifier: verifier, accessToken: 'synthetic-token',
        expectedSubject: 'account-a', credential: 'synthetic');
    await expectLater(enroll(), throwsStateError);
    await local.setForeground(true);
    await expectLater(enroll(), throwsStateError);
    await local.setAccountContext(onlineProfile: null);
    await expectLater(enroll(), throwsStateError);
    expect(requests, 0);
  });

  test('verified subject must match explicit online profile', () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      handler.resolve(Response<dynamic>(
          requestOptions: options, statusCode: 200,
          data: {'data': {'userId': 'account-a'}}));
    }));
    final local = access();
    await local.setForeground(true);
    await local.setAccountContext(onlineProfile: profileB);
    await expectLater(local.enroll(
        verifier: PrivateAccountVerifier(dio, authority: 'synthetic-dev'),
        accessToken: 'synthetic-token', expectedSubject: 'account-a',
        credential: 'synthetic'),
        throwsA(errorMessage('Private account mismatch')));
    expect(await const PrivateBindingStore(enabled: true).read(), isNull);
  });

  test('pending verification cannot enroll after context clears', () async {
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    final started = Completer<void>();
    final release = Completer<void>();
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      started.complete();
      await release.future;
      handler.resolve(Response<dynamic>(
          requestOptions: options, statusCode: 200,
          data: {'data': {'userId': 'account-a'}}));
    }));
    final local = access();
    await local.setForeground(true);
    await local.setAccountContext(onlineProfile: await derivePrivateProfileId(
        authority: 'synthetic-dev', subject: 'account-a'));
    Future<void> enroll() => local.enroll(
        verifier: PrivateAccountVerifier(dio, authority: 'synthetic-dev'),
        accessToken: 'synthetic-token', expectedSubject: 'account-a',
        credential: 'synthetic');
    final pending = enroll();
    final rejected = expectLater(pending,
        throwsA(errorMessage('Private enrollment cancelled')));
    await started.future;
    try {
      await expectLater(enroll(), throwsStateError);
      await expectLater(local.unlock('synthetic'), throwsStateError);
      await local.clearAccountContext();
    } finally {
      release.complete();
    }
    await rejected;
    expect(await const PrivateBindingStore(enabled: true).read(), isNull);
  });

  test('synthetic enrollment, local unlock, switch and background lock',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    const device = MethodChannel('evolua/private_device_key_v1');
    const store = MethodChannel('evolua/private_store_v1');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    Uint8List? persisted;
    messenger.setMockMethodCallHandler(device, (call) async {
      calls.add('device.${call.method}');
      final arguments = call.arguments as Map;
      switch (call.method) {
        case 'provision':
          return null;
        case 'seal':
        case 'open':
          // Host mock only; this is not native crypto proof.
          return Uint8List.fromList(arguments['bytes'] as Uint8List);
        case 'persist':
          persisted = Uint8List.fromList(arguments['bytes'] as Uint8List);
          return null;
        case 'read':
          return Uint8List.fromList(persisted!);
        default:
          throw StateError('Unexpected device operation');
      }
    });
    messenger.setMockMethodCallHandler(store, (call) async {
      calls.add('store.${call.method}');
      switch (call.method) {
        case 'create':
        case 'open':
          return 'synthetic-handle';
        case 'page':
          return [{'id': 'r1', 'createdAt': 1, 'body': 'synthetic'}];
        case 'close':
          return null;
        default:
          throw StateError('Unexpected store operation');
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(device, null);
      messenger.setMockMethodCallHandler(store, null);
      debugDefaultTargetPlatformOverride = null;
    });
    final dio = Dio();
    addTearDown(() => dio.close(force: true));
    var requests = 0;
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      requests++;
      expect(options.path, '/v1/auth/me');
      expect(options.headers['Authorization'], 'Bearer synthetic-token');
      expect(options.followRedirects, isFalse);
      handler.resolve(Response<dynamic>(
          requestOptions: options, statusCode: 200,
          data: {'data': {'userId': 'account-a'}}));
    }));
    final profile = await derivePrivateProfileId(
        authority: 'synthetic-dev', subject: 'account-a');
    const bindings = PrivateBindingStore(enabled: true);
    final identity = PrivateIdentity(
        device: const PrivateDeviceKey(enabled: true),
        store: const PrivateStore(enabled: true));
    final local = PrivateOfflineAccess(
        bindings: bindings, identity: identity, enabled: true);
    await local.setForeground(true);
    await local.setAccountContext(onlineProfile: profile);
    Future<void> enroll() => local.enroll(
        verifier: PrivateAccountVerifier(dio, authority: 'synthetic-dev'),
        accessToken: 'synthetic-token', expectedSubject: 'account-a',
        credential: 'synthetic');
    await enroll();
    expect(await bindings.read(), profile);
    expect(calls, ['device.provision', 'device.seal', 'device.persist',
        'store.create', 'store.close']);
    await expectLater(identity.page(), throwsStateError);
    await expectLater(enroll(), throwsStateError);
    expect(requests, 1);
    await local.setAccountContext(onlineProfile: null);
    await local.unlock('synthetic');
    expect((await identity.page()).single.id, 'r1');
    await local.setAccountContext(onlineProfile: profileB);
    await expectLater(identity.page(), throwsStateError);
    await expectLater(local.unlock('synthetic'), throwsStateError);
    await local.setAccountContext(onlineProfile: profile);
    await local.unlock('synthetic');
    await local.setForeground(false);
    await expectLater(identity.page(), throwsStateError);
    await expectLater(local.unlock('synthetic'), throwsStateError);
    expect(calls.where((call) => call == 'store.create'), hasLength(1));
    expect(calls.where((call) => call == 'store.open'), hasLength(2));
    expect(calls.where((call) => call == 'store.close'), hasLength(3));
    expect(requests, 1);
  });
}
