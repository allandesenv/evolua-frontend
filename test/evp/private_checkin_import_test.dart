import 'package:flutter_test/flutter_test.dart';
import 'package:evolua_frontend/features/emotional/data/models/private_checkin_import.dart';

void main() {
  Map<String, dynamic> sample() => {
    'id': 42, 'userId': 'synthetic-owner', 'mood': 'HAPPY',
    'reflection': 'Synthetic', 'energyLevel': 4,
    'createdAt': '2026-12-18T12:00:00Z', 'savedReading': true,
    'recommendedPractice': 'Synthetic practice',
    'aiInsight': {'insight': 'Synthetic', 'futureField': [1, 2]},
  };
  test('legacy payload preserves nested and unknown fields', () {
    final source = sample();
    final record = PrivateCheckInImport.encode(source,
        expectedUserId: 'synthetic-owner');
    expect(record.id, 'legacy-checkin-42');
    expect(PrivateCheckInImport.decode(record,
        expectedUserId: 'synthetic-owner'), source);
  });
  test('wrong owner rejected on encode and decode', () {
    expect(() => PrivateCheckInImport.encode(sample(),
        expectedUserId: 'other'), throwsStateError);
    final record = PrivateCheckInImport.encode(sample(),
        expectedUserId: 'synthetic-owner');
    expect(() => PrivateCheckInImport.decode(record,
        expectedUserId: 'other'), throwsStateError);
  });
}
