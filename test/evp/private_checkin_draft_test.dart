import 'package:flutter_test/flutter_test.dart';
import 'package:evolua_frontend/core/private_core/private_checkin.dart';

void main() {
  test('draft identity and payload survive serialization for retry', () {
    final draft = PrivateCheckIn.draft(
        mood: 'calm', reflection: 'synthetic', energyLevel: 3);
    final record = draft.toRecord();
    final restored = PrivateCheckIn.fromRecord(record).toRecord();
    expect(restored.id, record.id);
    expect(restored.createdAt, record.createdAt);
    expect(restored.body, record.body);
    expect(record.id, matches(RegExp(r'^local-[a-f0-9]{32}$')));
    final next = PrivateCheckIn.draft(
        mood: 'calm', reflection: 'synthetic', energyLevel: 3);
    expect(next.id, isNot(record.id));
  });
}
