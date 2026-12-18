import 'private_checkin.dart';

/// Pure local aggregation over the supplied records, not a clinical assessment.
/// The caller must supply the complete requested period, without duplicates.
final class PrivateMirrorSummary {
  const PrivateMirrorSummary._(this.count, this.averageEnergy, this.moods);
  final int count;
  final double? averageEnergy;
  final Map<String, int> moods;

  factory PrivateMirrorSummary.fromCheckIns(Iterable<PrivateCheckIn> records) {
    final moods = <String, int>{};
    final ids = <String>{};
    var energy = 0;
    for (final record in records) {
      if (!ids.add(record.id)) {
        throw ArgumentError('Duplicate local check-in');
      }
      moods.update(record.mood, (count) => count + 1, ifAbsent: () => 1);
      energy += record.energyLevel;
    }
    return PrivateMirrorSummary._(ids.length,
        ids.isEmpty ? null : energy / ids.length, Map.unmodifiable(moods));
  }
}
