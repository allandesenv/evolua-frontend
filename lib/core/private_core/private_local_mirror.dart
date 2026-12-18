import 'private_checkin.dart';
import 'private_mirror_summary.dart';

/// Explicit local-only summary. No API fallback or clinical interpretation.
final class PrivateLocalMirror {
  const PrivateLocalMirror(this._repository);
  final PrivateCheckInRepository _repository;

  Future<PrivateMirrorSummary> summarize({
    required int fromInclusive,
    required int toExclusive,
  }) async {
    if (fromInclusive < 0 || toExclusive <= fromInclusive) {
      throw ArgumentError('Invalid summary period');
    }
    final records = await _repository.completeHistory();
    return PrivateMirrorSummary.fromCheckIns(records.where((record) =>
        record.createdAt >= fromInclusive && record.createdAt < toExclusive));
  }
}
