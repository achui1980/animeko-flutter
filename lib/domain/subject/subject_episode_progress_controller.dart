import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/auth/secure_token_storage.dart';
import '../../data/subject/bangumi_episode_collection_api.dart';
import 'watching_collection_progress_controller.dart';

part 'subject_episode_progress_controller.g.dart';

const String _cacheKeyPrefix = 'episodeProgress:';

String episodeProgressCacheKey(int subjectId) => '$_cacheKeyPrefix$subjectId';

/// Manages per-episode watch progress ("Bangumi 点格子") for [subjectId].
///
/// Dual-write / graceful-degradation strategy:
/// 1. Reads local `SharedPreferences` cache (`episodeProgress:$subjectId`).
/// 2. If `secureTokenStorageProvider` holds a non-empty `bangumiAccessToken`,
///    fetches `BangumiEpisodeCollectionApi.getSubjectEpisodeStatuses`, merges
///    remote statuses onto local cache, and persists back to `SharedPreferences`
///    (silently falling back to local cache on network error).
/// 3. Mutations update local state + `SharedPreferences` optimistically, sync
///    to Bangumi when authenticated, and roll back both on remote failure.
@riverpod
class SubjectEpisodeProgressController
    extends _$SubjectEpisodeProgressController {
  @override
  Future<Map<int, EpisodeWatchStatus>> build(int subjectId) async {
    final cached = await _readCache(subjectId);
    final token = await _readBangumiToken();
    if (token == null) {
      return Map<int, EpisodeWatchStatus>.unmodifiable(cached);
    }

    try {
      final remote = await ref
          .read(bangumiEpisodeCollectionApiProvider)
          .getSubjectEpisodeStatuses(subjectId, bangumiAccessToken: token);
      final merged = <int, EpisodeWatchStatus>{...cached};
      for (final entry in remote.entries) {
        if (entry.value == EpisodeWatchStatus.unwatched) {
          merged.remove(entry.key);
        } else {
          merged[entry.key] = entry.value;
        }
      }
      await _writeCache(subjectId, merged);
      return Map<int, EpisodeWatchStatus>.unmodifiable(merged);
    } catch (_) {
      return Map<int, EpisodeWatchStatus>.unmodifiable(cached);
    }
  }

  /// Sets [episodeId] to [status] with optimistic local state + cache update,
  /// syncing to Bangumi if authenticated and rolling back on failure.
  Future<void> setEpisodeStatus(
    int episodeId,
    EpisodeWatchStatus status,
  ) async {
    final previous = Map<int, EpisodeWatchStatus>.from(await future);
    final next = Map<int, EpisodeWatchStatus>.from(previous);
    if (status == EpisodeWatchStatus.unwatched) {
      next.remove(episodeId);
    } else {
      next[episodeId] = status;
    }

    if (ref.mounted) {
      state = AsyncData(Map<int, EpisodeWatchStatus>.unmodifiable(next));
    }
    await _writeCache(subjectId, next);

    final token = await _readBangumiToken();
    if (token == null) return;

    try {
      await ref
          .read(bangumiEpisodeCollectionApiProvider)
          .putEpisodeStatus(episodeId, status, bangumiAccessToken: token);
    } catch (_) {
      if (ref.mounted) {
        state = AsyncData(Map<int, EpisodeWatchStatus>.unmodifiable(previous));
      }
      await _writeCache(subjectId, previous);
      rethrow;
    }
  }

  /// Marks all episodes in [orderedEpisodeIds] up to and including
  /// [targetEpisodeId] that are not yet [EpisodeWatchStatus.watched] as
  /// watched in a single batch call.
  Future<void> markWatchedUpTo(
    int targetEpisodeId,
    List<int> orderedEpisodeIds,
  ) async {
    final targetIndex = orderedEpisodeIds.indexOf(targetEpisodeId);
    if (targetIndex < 0) return;

    final previous = Map<int, EpisodeWatchStatus>.from(await future);
    final slice = orderedEpisodeIds.sublist(0, targetIndex + 1);
    final toMark = slice
        .where((id) => previous[id] != EpisodeWatchStatus.watched)
        .toList();
    if (toMark.isEmpty) return;

    final next = Map<int, EpisodeWatchStatus>.from(previous);
    for (final id in toMark) {
      next[id] = EpisodeWatchStatus.watched;
    }

    if (ref.mounted) {
      state = AsyncData(Map<int, EpisodeWatchStatus>.unmodifiable(next));
    }
    await _writeCache(subjectId, next);

    final token = await _readBangumiToken();
    if (token == null) return;

    try {
      await ref
          .read(bangumiEpisodeCollectionApiProvider)
          .patchBatchEpisodeStatus(
            subjectId,
            toMark,
            EpisodeWatchStatus.watched,
            bangumiAccessToken: token,
          );
    } catch (_) {
      if (ref.mounted) {
        state = AsyncData(Map<int, EpisodeWatchStatus>.unmodifiable(previous));
      }
      await _writeCache(subjectId, previous);
      rethrow;
    }
  }

  /// Called automatically (e.g. when playback reaches 85%): marks [episodeId]
  /// as [EpisodeWatchStatus.watched] if not already watched.
  Future<void> markWatchedAuto(int episodeId) async {
    final current = await future;
    if (current[episodeId] == EpisodeWatchStatus.watched) return;
    try {
      await setEpisodeStatus(episodeId, EpisodeWatchStatus.watched);
    } catch (_) {
      //Rollback already completed inside setEpisodeStatus; swallow so
      //background playback auto-marking never surfaces an unhandled exception.
    }
  }

  Future<String?> _readBangumiToken() async {
    try {
      final session = await ref.read(secureTokenStorageProvider).readSession();
      final token = session?.tokens.bangumiAccessToken;
      if (token == null || token.isEmpty) return null;
      return token;
    } catch (_) {
      return null;
    }
  }

  Future<Map<int, EpisodeWatchStatus>> _readCache(int id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(episodeProgressCacheKey(id));
      if (raw == null || raw.isEmpty) return <int, EpisodeWatchStatus>{};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <int, EpisodeWatchStatus>{};
      final result = <int, EpisodeWatchStatus>{};
      for (final entry in decoded.entries) {
        final epId = int.tryParse(entry.key.toString());
        if (epId == null) continue;
        final code = entry.value is int
            ? entry.value as int
            : int.tryParse(entry.value.toString());
        final status = EpisodeWatchStatus.fromCode(code);
        if (status != EpisodeWatchStatus.unwatched) {
          result[epId] = status;
        }
      }
      return result;
    } catch (_) {
      return <int, EpisodeWatchStatus>{};
    }
  }

  Future<void> _writeCache(int id, Map<int, EpisodeWatchStatus> map) async {
    invalidateWatchingProgressCache(id);
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = <String, int>{
        for (final entry in map.entries)
          if (entry.value != EpisodeWatchStatus.unwatched)
            entry.key.toString(): entry.value.code,
      };
      await prefs.setString(episodeProgressCacheKey(id), jsonEncode(encoded));
    } catch (_) {
      // Ignore storage plugin failures in environments without SharedPreferences.
    }
  }
}
