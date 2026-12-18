import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/play/last_played_episode_storage.dart';
import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../data/subject/subject_episode_models.dart';
import 'subject_episode_progress_controller.dart';
import 'subject_main_episodes_controller.dart';

part 'continue_watching_controller.g.dart';

bool _isEpisodeAired(SubjectEpisode ep, {DateTime? now}) {
  final date = DateTime.tryParse(ep.airdate.trim());
  if (date == null) return true;
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final airDay = DateTime(date.year, date.month, date.day);
  return !airDay.isAfter(today);
}

/// Resolves the target and its label together from the same progress snapshot.
@riverpod
Future<({SubjectEpisode? episode, bool resumed})> _continueWatchingResolution(
  Ref ref, {
  required int subjectId,
}) async {
  final episodes = await ref.watch(
    subjectMainEpisodesControllerProvider(subjectId: subjectId).future,
  );
  if (episodes.isEmpty) return (episode: null, resumed: false);

  int? lastPlayedId;
  try {
    final storage = await ref.watch(lastPlayedEpisodeStorageProvider.future);
    lastPlayedId = storage.get(subjectId);
  } catch (_) {
    lastPlayedId = null;
  }

  // Show the local choice immediately; recompute when synced progress arrives.
  final progress =
      ref.watch(subjectEpisodeProgressControllerProvider(subjectId)).value ??
      const <int, EpisodeWatchStatus>{};

  final storedIndex = episodes.indexWhere((ep) => ep.episodeId == lastPlayedId);
  var lastWatchedIndex = -1;
  for (var i = 0; i < episodes.length; i++) {
    if (progress[episodes[i].episodeId] == EpisodeWatchStatus.watched) {
      lastWatchedIndex = i;
    }
  }
  final resumed = storedIndex >= 0 || lastWatchedIndex >= 0;
  final anchor = storedIndex >= 0 ? storedIndex : lastWatchedIndex;
  if (anchor < 0) return (episode: episodes.first, resumed: false);
  if (storedIndex >= 0 &&
      progress[episodes[anchor].episodeId] != EpisodeWatchStatus.watched) {
    return (episode: episodes[anchor], resumed: resumed);
  }
  for (var i = anchor + 1; i < episodes.length; i++) {
    final ep = episodes[i];
    if (progress[ep.episodeId] != EpisodeWatchStatus.watched &&
        _isEpisodeAired(ep)) {
      return (episode: ep, resumed: resumed);
    }
  }
  return (episode: episodes[anchor], resumed: resumed);
}

/// The selected main episode, or null when the episode list is empty.
/// Episode-list errors propagate; storage and progress failures degrade safely.
@riverpod
Future<SubjectEpisode?> continueWatching(
  Ref ref, {
  required int subjectId,
}) async {
  final result = await ref.watch(
    _continueWatchingResolutionProvider(subjectId: subjectId).future,
  );
  return result.episode;
}

/// Whether selection is based on a valid local record or watched progress.
@riverpod
Future<bool> isContinueWatchingResumed(
  Ref ref, {
  required int subjectId,
}) async {
  final result = await ref.watch(
    _continueWatchingResolutionProvider(subjectId: subjectId).future,
  );
  return result.resumed;
}
