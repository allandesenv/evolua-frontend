import 'dart:convert';
import 'package:evolua_frontend/core/private_core/private_store.dart';
import 'check_in_dto.dart';

/// Staging codec for legacy records, not an active migration or entitlement source.
final class PrivateCheckInImport {
  static PrivateRecord encode(Map<String, dynamic> source,
      {required String expectedUserId}) {
    final id = source['id'];
    if (expectedUserId.isEmpty || source['userId'] != expectedUserId ||
        id is! int || id <= 0) {
      throw StateError('Invalid legacy check-in ownership or identifier');
    }
    final dto = CheckInDto.fromJson(source);
    return PrivateRecord(id: 'legacy-checkin-$id',
        createdAt: dto.createdAt.millisecondsSinceEpoch,
        body: jsonEncode({'v': 1, 'type': 'legacy-checkin', 'payload': source}));
  }

  static Map<String, dynamic> decode(PrivateRecord record,
      {required String expectedUserId}) {
    final value = jsonDecode(record.body);
    if (value is! Map<String, dynamic> || value['v'] != 1 ||
        value['type'] != 'legacy-checkin' ||
        value['payload'] is! Map<String, dynamic>) {
      throw FormatException('Invalid legacy check-in envelope');
    }
    final payload = value['payload'] as Map<String, dynamic>;
    final canonical = encode(payload, expectedUserId: expectedUserId);
    if (canonical.id != record.id || canonical.createdAt != record.createdAt) {
      throw StateError('Legacy check-in metadata mismatch');
    }
    return payload;
  }
}
