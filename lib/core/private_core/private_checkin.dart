import 'dart:convert';
import 'private_identity.dart';
import 'private_store.dart';

/// Versioned local check-in payload. No network or entitlement authority.
final class PrivateCheckIn {
  PrivateCheckIn({required this.id, required this.createdAt,
    required this.mood, required this.reflection, required this.energyLevel}) {
    if (mood.trim().isEmpty || mood.length > 64 ||
        reflection.length > 12000 || energyLevel < 1 || energyLevel > 5) {
      throw ArgumentError('Invalid local check-in');
    }
  }
  final String id;
  final int createdAt;
  final String mood;
  final String reflection;
  final int energyLevel;

  PrivateRecord toRecord() => PrivateRecord(id: id, createdAt: createdAt,
      body: jsonEncode({'v': 1, 'type': 'checkin', 'mood': mood,
        'reflection': reflection, 'energyLevel': energyLevel}));

  factory PrivateCheckIn.fromRecord(PrivateRecord record) {
    final data = jsonDecode(record.body);
    if (data is! Map<String, dynamic> || data['v'] != 1 ||
        data['type'] != 'checkin') {
      throw FormatException('Unsupported local check-in');
    }
    return PrivateCheckIn(id: record.id, createdAt: record.createdAt,
        mood: data['mood'] as String, reflection: data['reflection'] as String,
        energyLevel: data['energyLevel'] as int);
  }
}

/// Local check-ins only; legacy staging records are excluded.
final class PrivateCheckInRepository {
  const PrivateCheckInRepository(this._identity, {bool Function()? authorize})
      : _authorize = authorize;
  final PrivateIdentity _identity;
  final bool Function()? _authorize;

  void _requireAccess() {
    if (_authorize != null && !_authorize()) {
      throw StateError('Private access locked');
    }
  }

  Future<void> save(PrivateCheckIn checkIn) async {
    _requireAccess();
    await _identity.insertBatch([checkIn.toRecord()]);
    _requireAccess();
  }

  Future<List<PrivateCheckIn>> completeHistory({int maxRecords = 10000}) async {
    _requireAccess();
    final records = await _identity.readComplete(
        kind: 'checkin', maxRecords: maxRecords);
    _requireAccess();
    return List<PrivateCheckIn>.unmodifiable(
        records.map(PrivateCheckIn.fromRecord));
  }

  Future<List<PrivateCheckIn>> history({int limit = 30,
      PrivateCheckIn? before}) async {
    _requireAccess();
    final records = await _identity.page(limit: limit, before: before?.toRecord(), kind: 'checkin');
    _requireAccess();
    return List.unmodifiable(records.map(PrivateCheckIn.fromRecord));
  }
}
