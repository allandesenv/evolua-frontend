import 'private_store.dart';

/// Pure reconciliation of a bounded import batch against existing records.
/// Caller must obtain a complete matching snapshot and serialize the write.
final class PrivateImportPlan {
  static List<PrivateRecord> missing({
    required Iterable<PrivateRecord> incoming,
    required Iterable<PrivateRecord> existing,
  }) {
    final known = <String, PrivateRecord>{};
    for (final row in existing) {
      if (known.containsKey(row.id)) {
        throw StateError('Duplicate existing record');
      }
      known[row.id] = row;
    }
    final pending = <PrivateRecord>[];
    var count = 0;
    for (final row in incoming) {
      if (++count > 100) throw ArgumentError('Import batch too large');
      final previous = known[row.id];
      if (previous != null) {
        if (previous.createdAt != row.createdAt || previous.body != row.body) {
          throw StateError('Private import conflict');
        }
        continue;
      }
      known[row.id] = row;
      pending.add(row);
    }
    return List.unmodifiable(pending);
  }
}
