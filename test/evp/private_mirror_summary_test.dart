import 'package:flutter_test/flutter_test.dart';
import 'package:evolua_frontend/core/private_core/private_checkin.dart';
import 'package:evolua_frontend/core/private_core/private_mirror_summary.dart';

void main() {
  PrivateCheckIn row(String id, String mood, int energy) => PrivateCheckIn(
      id: id, createdAt: 123, mood: mood, reflection: '', energyLevel: energy);
  test('empty period does not invent energy', () {
    final summary = PrivateMirrorSummary.fromCheckIns([]);
    expect(summary.count, 0);
    expect(summary.averageEnergy, isNull);
    expect(summary.moods, isEmpty);
  });
  test('local aggregation counts moods and averages energy', () {
    final summary = PrivateMirrorSummary.fromCheckIns([
      row('a', 'HAPPY', 5), row('b', 'HAPPY', 3), row('c', 'SAD', 1),
    ]);
    expect(summary.count, 3);
    expect(summary.averageEnergy, 3);
    expect(summary.moods, {'HAPPY': 2, 'SAD': 1});
  });
  test('duplicate record rejected', () {
    expect(() => PrivateMirrorSummary.fromCheckIns([
      row('a', 'HAPPY', 5), row('a', 'HAPPY', 5),
    ]), throwsArgumentError);
  });
}
