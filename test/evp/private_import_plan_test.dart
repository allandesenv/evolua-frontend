import 'package:flutter_test/flutter_test.dart';
import 'package:evolua_frontend/core/private_core/private_store.dart';
import 'package:evolua_frontend/core/private_core/private_import_plan.dart';

void main() {
  PrivateRecord row(String id, {String body = 'synthetic', int time = 1}) =>
      PrivateRecord(id: id, createdAt: time, body: body);
  test('resume skips identical records and repeated incoming IDs', () {
    final a = row('a');
    final b = row('b');
    expect(PrivateImportPlan.missing(incoming: [a, b, b], existing: [a]), [b]);
  });
  test('conflicting payload or timestamp fails closed', () {
    for (final conflict in [row('a', body: 'different'), row('a', time: 2)]) {
      expect(() => PrivateImportPlan.missing(
          incoming: [conflict], existing: [row('a')]), throwsStateError);
    }
  });
  test('duplicate existing snapshot rejected', () {
    expect(() => PrivateImportPlan.missing(
        incoming: [], existing: [row('a'), row('a')]), throwsStateError);
  });
  test('oversized incoming batch rejected', () {
    expect(() => PrivateImportPlan.missing(
        incoming: List.generate(101, (i) => row('r$i')), existing: []),
        throwsArgumentError);
  });
}
