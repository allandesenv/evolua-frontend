import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'private_device_key.dart';
import 'private_key_envelope.dart';
import 'private_store.dart';

/// One coordinator per application scope. No online authentication authority.
final class PrivateIdentity {
  PrivateIdentity({required PrivateDeviceKey device,
    required PrivateStore store,
    PrivateKeyEnvelopeService envelopes = const PrivateKeyEnvelopeService()})
      : _device = device, _store = store, _envelopes = envelopes;

  final PrivateDeviceKey _device;
  final PrivateStore _store;
  final PrivateKeyEnvelopeService _envelopes;
  PrivateStoreSession? _session;
  Future<void> _tail = Future<void>.value();
  int _generation = 0;
  final ValueNotifier<bool> _unlocked = ValueNotifier(false);
  ValueListenable<bool> get unlocked => _unlocked;

  int _invalidate() {
    final generation = ++_generation;
    _unlocked.value = false;
    return generation;
  }

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  /// Explicit new-profile operation only. Never use to recover an existing profile.
  Future<void> provision(String profile, String credential) {
    final generation = _invalidate();
    return _serial(() async {
      await _close();
      _requireCurrent(generation);
      final dek = _envelopes.generateDek();
      try {
        final envelope = await _envelopes.wrap(dek: dek, credential: credential,
            profileId: profile, purpose: PrivateKeyPurpose.local);
        _requireCurrent(generation);
        await _device.provision(profile);
        final wrapped = await _device.seal(profile,
            Uint8List.fromList(utf8.encode(envelope.encode())));
        await _device.persist(profile, wrapped);
        _requireCurrent(generation);
        final session = await _store.create(profile, dek);
        await _accept(session, generation);
      } finally {
        dek.destroy();
      }
    });
  }

  Future<void> unlock(String profile, String credential) {
    final generation = _invalidate();
    return _serial(() async {
      await _close();
      _requireCurrent(generation);
      if (kDebugMode) debugPrint('EVP_QA ENVELOPE_READ_BEGIN');
      final wrapped = await _device.read(profile);
      if (kDebugMode) debugPrint('EVP_QA ENVELOPE_READ_PASS');
      final clear = await _device.open(profile, wrapped);
      if (kDebugMode) debugPrint('EVP_QA DEVICE_KEY_PASS');
      SecretKeyData? dek;
      try {
        final envelope = PrivateKeyEnvelope.decode(utf8.decode(clear));
        dek = await _envelopes.unwrap(envelope: envelope, credential: credential,
            profileId: profile, purpose: PrivateKeyPurpose.local);
        _requireCurrent(generation);
        if (kDebugMode) debugPrint('EVP_QA KEY_UNWRAP_PASS');
        final session = await _store.open(profile, dek);
        if (kDebugMode) debugPrint('EVP_QA STORE_SESSION_PASS');
        await _accept(session, generation);
        if (kDebugMode) debugPrint('EVP_QA IDENTITY_UNLOCK_PASS');
      } finally {
        clear.fillRange(0, clear.length, 0);
        dek?.destroy();
      }
    });
  }

  void _requireCurrent(int generation) {
    if (generation != _generation) throw StateError('Private operation cancelled');
  }

  Future<void> _accept(PrivateStoreSession session, int generation) async {
    if (generation != _generation) {
      await session.close();
      throw StateError('Private operation cancelled');
    }
    _session = session;
    _unlocked.value = true;
  }

  Future<void> _close() async {
    final session = _session;
    _session = null;
    await session?.close();
  }

  Future<void> lock() {
    _invalidate();
    return _serial(_close);
  }

  // No raw session exposed. Results from an invalidated generation are rejected.
  Future<void> insertBatch(List<PrivateRecord> records) =>
      _writeBatch(records, reconcile: false);

  Future<void> reconcileBatch(List<PrivateRecord> records) =>
      _writeBatch(records, reconcile: true);

  Future<void> _writeBatch(List<PrivateRecord> records, {required bool reconcile}) {
    final generation = _generation;
    final snapshot = List<PrivateRecord>.unmodifiable(records);
    return _serial(() async {
      _requireCurrent(generation);
      final session = _session;
      if (session == null) throw StateError('Private identity locked');
      if (reconcile) {
        await session.reconcileBatch(snapshot);
      } else {
        await session.insertBatch(snapshot);
      }
      _requireCurrent(generation);
    });
  }

  /// Bounded complete read under one serialized identity generation.
  /// Reject overflow rather than silently returning a partial summary.
  Future<List<PrivateRecord>> readComplete({required String kind,
      int maxRecords = 10000}) {
    if (maxRecords < 1 || maxRecords > 10000) {
      throw ArgumentError('Invalid complete read bound');
    }
    final generation = _generation;
    return _serial(() async {
      _requireCurrent(generation);
      final session = _session;
      if (session == null) throw StateError('Private identity locked');
      final result = <PrivateRecord>[];
      PrivateRecord? before;
      while (true) {
        _requireCurrent(generation);
        final rows = await session.page(limit: 100, before: before, kind: kind);
        _requireCurrent(generation);
        if (result.length + rows.length > maxRecords) {
          throw StateError('Private summary bound exceeded');
        }
        result.addAll(rows);
        if (rows.length < 100) break;
        before = rows.last;
      }
      return List<PrivateRecord>.unmodifiable(result);
    });
  }

  Future<List<PrivateRecord>> page({int limit = 30, PrivateRecord? before, String? kind}) {
    final generation = _generation;
    return _serial(() async {
      _requireCurrent(generation);
      final session = _session;
      if (session == null) throw StateError('Private identity locked');
      final rows = await session.page(limit: limit, before: before, kind: kind);
      _requireCurrent(generation);
      return rows;
    });
  }
}
