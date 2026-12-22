import '../../data/play/watch_history_storage.dart';

/// Backfills missing cover URLs on [entries] via Bangumi's public subject
/// endpoint (`GET /v0/subjects/{id}`), persisting any discovered URLs back into
/// [storage] in place.
///
/// Returns `true` if at least one entry in [storage] was updated.
Future<bool> backfillWatchHistoryCovers({
  required WatchHistoryStorage storage,
  required Iterable<WatchHistoryEntry> entries,
  required Future<String?> Function(int subjectId) fetchRemoteCover,
  required bool Function() isAlive,
  Set<int>? attemptedSubjectIds,
  int maxConcurrency = 3,
}) async {
  final missingIds = <int>[];
  final seen = <int>{};
  for (final entry in entries) {
    if (entry.imageUrl != null && entry.imageUrl!.isNotEmpty) continue;
    if (!seen.add(entry.subjectId)) continue;
    if (attemptedSubjectIds != null &&
        !attemptedSubjectIds.add(entry.subjectId)) {
      continue;
    }
    missingIds.add(entry.subjectId);
  }
  if (missingIds.isEmpty || !isAlive()) return false;

  var anyUpdated = false;
  var nextIndex = 0;
  Future<void> worker() async {
    while (isAlive() && nextIndex < missingIds.length) {
      final subjectId = missingIds[nextIndex++];
      String? remoteUrl;
      try {
        remoteUrl = await fetchRemoteCover(subjectId);
      } catch (_) {
        remoteUrl = null;
      }
      if (!isAlive() || remoteUrl == null || remoteUrl.isEmpty) continue;
      if (await storage.updateImageUrl(subjectId, remoteUrl)) {
        anyUpdated = true;
      }
    }
  }

  final workerCount = missingIds.length < maxConcurrency
      ? missingIds.length
      : maxConcurrency;
  await Future.wait(List.generate(workerCount, (_) => worker()));
  return anyUpdated;
}
