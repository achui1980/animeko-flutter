// lib/domain/play/episode_skip_controller.dart
import 'dart:async';

import 'package:animeko_flutter/data/play/anilist_mal_mapper.dart';
import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/domain/play/mpv_chapter_parser.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/play/skip_segment_resolver.dart';
import 'package:animeko_flutter/domain/subject/subject_detail_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'episode_skip_controller.g.dart';

@riverpod
class EpisodeSkipController extends _$EpisodeSkipController {
  dynamic _rawChapters;
  List<ParsedMpvChapter> _chapters = const [];
  List<CloudSkipInterval> _cloudIntervals = const [];
  Duration _duration = Duration.zero;
  int _fallbackOpSpanSec = 85;
  PlaybackPreferencesStorage? _prefs;

  @override
  EpisodeSkipPlan build({required int subjectId, String? episodeNumber}) {
    _rawChapters = null;
    _chapters = const [];
    _cloudIntervals = const [];
    _duration = Duration.zero;
    _fallbackOpSpanSec = 85;
    _prefs = null;

    unawaited(
      _loadCloudAndPrefs(subjectId: subjectId, episodeNumber: episodeNumber),
    );
    return const EpisodeSkipPlan();
  }

  void updateMpvChapters(dynamic rawChapters, {required Duration duration}) {
    _rawChapters = rawChapters;
    if (duration > Duration.zero) {
      _duration = duration;
    }
    _chapters = parseMpvChapterList(_rawChapters, duration: _duration);
    _rebuildPlan();
  }

  void updateDuration(Duration duration) {
    if (duration <= Duration.zero || duration == _duration) return;
    _duration = duration;
    if (_rawChapters != null) {
      _chapters = parseMpvChapterList(_rawChapters, duration: _duration);
    }
    _rebuildPlan();
  }

  void _rebuildPlan() {
    if (!ref.mounted) return;
    var nextPlan = SkipSegmentResolver.resolve(
      chapters: _chapters,
      cloudIntervals: _cloudIntervals,
      duration: _duration,
      fallbackOpSpanSec: _fallbackOpSpanSec,
    );
    final op = nextPlan.opening;
    if (op != null && op.canAutoSkip) {
      final spanSec = op.length.inSeconds;
      if (spanSec >= 30 && spanSec <= 180 && spanSec != _fallbackOpSpanSec) {
        _fallbackOpSpanSec = spanSec;
        final prefs = _prefs;
        if (prefs != null && subjectId > 0) {
          prefs.setSubjectOpSpanSec(subjectId, spanSec).ignore();
        }
        nextPlan = SkipSegmentResolver.resolve(
          chapters: _chapters,
          cloudIntervals: _cloudIntervals,
          duration: _duration,
          fallbackOpSpanSec: _fallbackOpSpanSec,
        );
      }
    }
    state = nextPlan;
  }

  Future<void> _loadCloudAndPrefs({
    required int subjectId,
    required String? episodeNumber,
  }) async {
    try {
      final prefs = await ref.read(playbackPreferencesStorageProvider.future);
      if (!ref.mounted) return;
      _prefs = prefs;
      _fallbackOpSpanSec = prefs.getSubjectOpSpanSec(subjectId);
      _rebuildPlan();
    } catch (_) {
      // Ignore storage failure in isolated test harnesses.
    }

    if (subjectId <= 0 || episodeNumber == null || episodeNumber.isEmpty) {
      return;
    }

    try {
      final cache = ref.read(skipCacheRepositoryProvider);
      final malEntry = await cache.readMalId(subjectId);
      if (!ref.mounted) return;

      int? malId;
      if (malEntry != null) {
        malId = malEntry.malId;
      } else {
        final detail = await ref.read(
          subjectDetailControllerProvider(subjectId: subjectId).future,
        );
        if (!ref.mounted) return;
        malId = await ref.read(aniListMalMapperProvider).resolveMalId(detail);
        if (!ref.mounted) return;
        await cache.saveMalId(subjectId, malId);
      }

      if (malId == null || !ref.mounted) return;

      final cachedIntervals = await cache.readSkipIntervals(
        malId,
        episodeNumber,
      );
      if (!ref.mounted) return;
      if (cachedIntervals != null) {
        _cloudIntervals = cachedIntervals;
        _rebuildPlan();
      } else {
        final fetchedIntervals = await ref
            .read(aniskipApiProvider)
            .fetchSkipIntervals(malId: malId, episodeNumber: episodeNumber);
        if (!ref.mounted) return;
        _cloudIntervals = fetchedIntervals;
        _rebuildPlan();
        await cache.saveSkipIntervals(malId, episodeNumber, fetchedIntervals);
        if (!ref.mounted) return;
      }
    } catch (_) {
      // Fail open silently: L1 mpv chapters and L3 manual +85s continue working.
    }
  }
}
