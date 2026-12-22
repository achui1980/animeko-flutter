import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/play/last_played_episode_storage.dart';
import '../../data/play/watch_history_storage.dart';
import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../data/subject/subject_api.dart';
import '../../data/subject/subject_episode_models.dart';
import '../../data/subject/subject_models.dart';
import 'subject_episode_progress_controller.dart';

part 'watching_collection_progress_controller.g.dart';

/// Maximum concurrent network fetches when loading progress for cards on the
/// "在看" tab so scrolling never floods `api.animeko.org` or `api.bgm.tv`.
const int kMaxWatchingProgressConcurrentFetches = 4;

/// Active per-container caches registered for top-level invalidation via
/// [invalidateWatchingProgressCache].
final Set<Map<int, WatchingSubjectProgress>> _registeredProgressCaches = {};

/// Clears cached [WatchingSubjectProgress] entries across active containers.
///
/// Pass [subjectId] to invalidate a single subject (e.g. after returning from
/// playback), or omit it to clear all cached entries (e.g. pull-to-refresh).
void invalidateWatchingProgressCache([int? subjectId]) {
  for (final cache in _registeredProgressCaches) {
    if (subjectId == null) {
      cache.clear();
    } else {
      cache.remove(subjectId);
    }
  }
}

/// Pure-Dart async semaphore bounding concurrent executions to [maxPermits].
class _AsyncSemaphore {
  _AsyncSemaphore(this.maxPermits) : assert(maxPermits > 0);

  final int maxPermits;
  int _inUse = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() action) async {
    if (_inUse >= maxPermits) {
      final gate = Completer<void>();
      _waiters.addLast(gate);
      await gate.future;
    } else {
      _inUse++;
    }
    try {
      return await action();
    } finally {
      if (_waiters.isNotEmpty) {
        final next = _waiters.removeFirst();
        next.complete();
      } else {
        _inUse--;
      }
    }
  }
}

/// Formats a [SubjectEpisode]'s number (e.g. `'01'`, `'12'`, `'12.5'`) or
/// returns `''` when neither `ep` nor a positive `sort` is available.
String formatWatchingEpisodeNumber(SubjectEpisode episode) {
  final rawEp = episode.ep?.trim() ?? '';
  final raw = rawEp.isNotEmpty
      ? rawEp
      : (episode.sort > 0
            ? (episode.sort == episode.sort.roundToDouble()
                  ? '${episode.sort.toInt()}'
                  : '${episode.sort}')
            : '');
  if (raw.isEmpty) return '';
  final parsedInt = int.tryParse(raw);
  if (parsedInt != null && parsedInt >= 0) {
    return parsedInt.toString().padLeft(2, '0');
  }
  return raw;
}

/// Aggregated watching progress for a single subject in the "在看" tab.
class WatchingSubjectProgress {
  const WatchingSubjectProgress({
    required this.subjectId,
    required this.watchedCount,
    required this.airedCount,
    required this.totalCount,
    required this.unwatchedAiredCount,
    required this.nextEpisode,
    this.mainEpisodes = const [],
  });

  final int subjectId;
  final int watchedCount;
  final int airedCount;
  final int totalCount;
  final int unwatchedAiredCount;
  final SubjectEpisode? nextEpisode;
  final List<SubjectEpisode> mainEpisodes;

  /// Linear progress value in `[0.0, 1.0]`.
  double get progressFraction {
    final denominator = totalCount > 0 ? totalCount : max(1, airedCount);
    return (watchedCount / max(1, denominator)).clamp(0.0, 1.0);
  }

  /// Human-readable Chinese progress text (e.g. `'已看 5 / 12 话'`).
  String get progressText {
    if (totalCount > 0) {
      return '已看 $watchedCount / $totalCount 话';
    }
    if (airedCount > 0) {
      return '已看 $watchedCount / 更新至 $airedCount 话';
    }
    return '已看 $watchedCount 话';
  }

  /// Label for the 1-tap quick-resume button, or `null` when caught up.
  String? get nextEpisodeLabel {
    final ep = nextEpisode;
    if (ep == null) return null;
    final prefix = watchedCount == 0 ? '开始观看' : '续播';
    final number = formatWatchingEpisodeNumber(ep);
    if (number.isNotEmpty) {
      return '$prefix EP.$number';
    }
    final title = ep.displayName.isNotEmpty ? ep.displayName : '下一话';
    return '$prefix $title';
  }
}

/// Clock provider for deterministic testing of aired-episode calculation.
@riverpod
DateTime Function() watchingProgressNow(Ref ref) => DateTime.now;

@Riverpod(keepAlive: true)
Map<int, WatchingSubjectProgress> _watchingProgressCache(Ref ref) {
  final cache = <int, WatchingSubjectProgress>{};
  _registeredProgressCaches.add(cache);
  ref.onDispose(() => _registeredProgressCaches.remove(cache));
  return cache;
}

@Riverpod(keepAlive: true)
_AsyncSemaphore _watchingProgressSemaphore(Ref ref) {
  return _AsyncSemaphore(kMaxWatchingProgressConcurrentFetches);
}

DateTime? _parseAirDay(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final parsed = DateTime.tryParse(trimmed);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// Resolves watching progress, unwatched aired count, and next episode for
/// [subjectId] using bounded concurrency and an in-memory per-container cache.
@riverpod
Future<WatchingSubjectProgress?> watchingSubjectProgress(
  Ref ref,
  int subjectId,
) async {
  final cache = ref.watch(_watchingProgressCacheProvider);
  final semaphore = ref.watch(_watchingProgressSemaphoreProvider);
  final nowFn = ref.watch(watchingProgressNowProvider);

  ref.listen<AsyncValue<Map<int, EpisodeWatchStatus>>>(
    subjectEpisodeProgressControllerProvider(subjectId),
    (previous, next) {
      if (previous != null && previous.hasValue && next.hasValue) {
        cache.remove(subjectId);
        ref.invalidateSelf();
      }
    },
  );

  final cached = cache[subjectId];
  if (cached != null) return cached;

  return semaphore.run(() async {
    final rechecked = cache[subjectId];
    if (rechecked != null) return rechecked;

    final detail = await _fetchSubjectDetailSafely(ref, subjectId);
    if (detail == null) return null;

    final allEpisodes = detail.episodes ?? const <SubjectEpisode>[];
    final mainEpisodes = allEpisodes.where((ep) => ep.isMain).toList()
      ..sort((a, b) => a.sort.compareTo(b.sort));
    final totalCount = mainEpisodes.length;

    final now = nowFn();
    final today = DateTime(now.year, now.month, now.day);
    final hasAnyKnownAirDate = mainEpisodes.any(
      (ep) => _parseAirDay(ep.airdate) != null,
    );

    bool isAired(SubjectEpisode ep) {
      final airDay = _parseAirDay(ep.airdate);
      if (airDay == null) {
        return !hasAnyKnownAirDate;
      }
      return !airDay.isAfter(today);
    }

    final airedEpisodes = mainEpisodes.where(isAired).toList();
    final airedCount = airedEpisodes.length;

    Map<int, EpisodeWatchStatus> statuses = const {};
    try {
      statuses = await ref.read(
        subjectEpisodeProgressControllerProvider(subjectId).future,
      );
    } catch (_) {
      statuses = const {};
    }

    int? lastPlayedId;
    try {
      final lastStorage = await ref.read(
        lastPlayedEpisodeStorageProvider.future,
      );
      lastPlayedId = lastStorage.get(subjectId);
    } catch (_) {
      lastPlayedId = null;
    }

    WatchHistoryEntry? historyEntry;
    try {
      final historyStorage = await ref.read(watchHistoryStorageProvider.future);
      final entries = await historyStorage.getAll();
      for (final entry in entries) {
        if (entry.subjectId == subjectId) {
          historyEntry = entry;
          break;
        }
      }
    } catch (_) {
      historyEntry = null;
    }

    final watchedIds = <int>{
      for (final ep in mainEpisodes)
        if (statuses[ep.episodeId] == EpisodeWatchStatus.watched) ep.episodeId,
    };

    // Fallback to local watch history / last played episode when Bangumi
    // statuses are empty.
    if (watchedIds.isEmpty) {
      final localEpId = historyEntry?.bangumiEpisodeId ?? lastPlayedId;
      if (localEpId != null) {
        final idx = mainEpisodes.indexWhere((ep) => ep.episodeId == localEpId);
        if (idx >= 0) {
          for (var i = 0; i < idx; i++) {
            watchedIds.add(mainEpisodes[i].episodeId);
          }
          final finishedCurrent =
              historyEntry != null &&
              historyEntry.bangumiEpisodeId == localEpId &&
              historyEntry.durationMs > 0 &&
              historyEntry.positionMs >= historyEntry.durationMs * 0.9;
          if (finishedCurrent) {
            watchedIds.add(mainEpisodes[idx].episodeId);
          }
        }
      }
    }

    final watchedCount = watchedIds.length;
    final unwatchedAiredCount = max(0, airedCount - watchedCount);

    SubjectEpisode? nextEpisode;
    for (final ep in airedEpisodes) {
      if (!watchedIds.contains(ep.episodeId)) {
        nextEpisode = ep;
        break;
      }
    }
    if (nextEpisode == null && lastPlayedId != null) {
      for (final ep in allEpisodes) {
        if (ep.episodeId == lastPlayedId && ep.isPlayable) {
          nextEpisode = ep;
          break;
        }
      }
    }
    if (nextEpisode == null && watchedCount == 0 && mainEpisodes.isNotEmpty) {
      nextEpisode = mainEpisodes.first;
    }

    final progress = WatchingSubjectProgress(
      subjectId: subjectId,
      watchedCount: watchedCount,
      airedCount: airedCount,
      totalCount: totalCount,
      unwatchedAiredCount: unwatchedAiredCount,
      nextEpisode: nextEpisode,
      mainEpisodes: mainEpisodes,
    );
    cache[subjectId] = progress;
    return progress;
  });
}

Future<SubjectDetail?> _fetchSubjectDetailSafely(Ref ref, int subjectId) async {
  try {
    return await ref.read(subjectApiProvider).getSubject(subjectId);
  } catch (_) {
    return null;
  }
}
