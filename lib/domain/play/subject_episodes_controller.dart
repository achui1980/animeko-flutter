// lib/domain/play/subject_episodes_controller.dart
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/agedm/agedm_models.dart';
import '../../data/anime1/anime1_models.dart';
import '../../data/dilidili/dilidili_models.dart';
import '../../data/omofun/omofun_models.dart';
import '../../data/play/source_override_storage.dart';
import '../../data/rss/rss_media_source.dart';
import '../../data/subject/subject_models.dart';
import '../../data/xifan/xifan_models.dart';
import '../../data/yinghua/yinghua_models.dart';
import '../media/media_registry.dart';
import '../media/media_source.dart';
import '../media/title_matcher.dart';
import '../subject/subject_detail_controller.dart';

part 'subject_episodes_controller.g.dart';

const _maxFallbackAliases = 3;

/// Thrown when *no* registered [MediaSource] has a matching candidate
/// (or every source that had one also failed to list its episodes) for
/// the requested subject title -- see [matchBest]. Not a
/// network/parsing failure by itself (a single source's own failure is
/// swallowed silently, see `_fetchFromSource`); retrying without
/// changing the title produces the same result, so the UI shows an
/// empty "not found" state instead of a retry button (see
/// `SubjectDetailScreen`).
class MediaNotFoundException implements Exception {
  const MediaNotFoundException();

  @override
  String toString() =>
      'MediaNotFoundException: no source has a matching subject';
}

/// One [MediaEpisode] together with which [MediaSource.id] it came from
/// -- used by `SubjectDetailScreen` to show a per-episode source badge,
/// and by `EpisodePlayController` to find the right [MediaSource] to
/// resolve playback with.
class MergedEpisode {
  const MergedEpisode({required this.episode, required this.sourceId});

  final MediaEpisode episode;
  final String sourceId;

  String get title => episode.title;
}

/// Extracts a stable per-source identifier from a [MediaCandidate].
///
/// Since `MediaCandidate` itself only exposes `sourceId` and `title`,
/// this inspects the known concrete candidate models first, then falls
/// back to common identifier getters (`.id`, `.vodId`, `.slug`) or
/// [MediaCandidate.title].
String mediaCandidateId(MediaCandidate candidate) {
  switch (candidate) {
    case XifanBangumi(:final backend, :final id):
      return '${backend.name}:$id';
    case AgedmAnime(:final id):
      return '$id';
    case YinghuaBangumi(:final id):
      return '$id';
    case Anime1Category(:final id):
      return '$id';
    case OmofunCandidate(:final vodId):
      return vodId;
    case DilidiliAnime(:final slug):
      return slug;
    case RssSeriesCandidate(:final title):
      return title;
  }

  final dynamic dynamicCandidate = candidate;
  try {
    final Object? rawId = dynamicCandidate.id;
    if (rawId != null) return '$rawId';
  } on Object {
    // Candidate has no `.id` getter.
  }
  try {
    final Object? rawVodId = dynamicCandidate.vodId;
    if (rawVodId != null) return '$rawVodId';
  } on Object {
    // Candidate has no `.vodId` getter.
  }
  try {
    final Object? rawSlug = dynamicCandidate.slug;
    if (rawSlug != null) return '$rawSlug';
  } on Object {
    // Candidate has no `.slug` getter.
  }
  return candidate.title;
}

bool _matchesCandidateId(MediaCandidate candidate, String targetId) {
  if (mediaCandidateId(candidate) == targetId) return true;
  if (candidate is XifanBangumi && '${candidate.id}' == targetId) return true;
  return false;
}

@riverpod
class SubjectEpisodesController extends _$SubjectEpisodesController {
  @override
  Future<List<MergedEpisode>> build({
    required int subjectId,
    required String subjectName,
  }) async {
    final sources = ref.watch(mediaSourcesProvider);

    // Read already-loaded subject detail (if mounted and resolved) for
    // original `name` and `aliases` fallback without blocking on or
    // starting an unmounted network request.
    final detailProvider = subjectDetailControllerProvider(
      subjectId: subjectId,
    );
    final SubjectDetail? detail = ref.exists(detailProvider)
        ? ref.watch(detailProvider).value
        : null;

    SourceOverrideStorage? overrideStorage;
    try {
      overrideStorage = await ref.read(sourceOverrideStorageProvider.future);
    } catch (_) {
      overrideStorage = null;
    }

    final fallbackQueries = _buildFallbackQueries(subjectName, detail);
    final allTargetTitles = _buildAllTargetTitles(subjectName, detail);

    // Query every source concurrently -- one source's latency/failure
    // must not block or fail the others (Decision 7: silent ignore).
    final results = await Future.wait(
      sources.map(
        (source) => _fetchFromSource(
          source: source,
          subjectName: subjectName,
          subjectId: subjectId,
          binding: overrideStorage?.getBinding(subjectId, source.id),
          fallbackQueries: fallbackQueries,
          allTargetTitles: allTargetTitles,
        ),
      ),
    );

    final merged = results.expand((episodes) => episodes).toList();
    if (merged.isEmpty) {
      throw const MediaNotFoundException();
    }
    return merged;
  }

  /// Searches a single [source] with a user-entered [query] for manual
  /// rebinding in the UI.
  Future<List<MediaCandidate>> searchSource(
    MediaSource source,
    String query,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    return source.search(trimmed, subjectId: subjectId);
  }

  /// Saves a manual [SourceManualBinding] and triggers a refresh of the
  /// merged episode list.
  Future<void> setManualBinding(SourceManualBinding binding) async {
    final storage = await ref.read(sourceOverrideStorageProvider.future);
    await storage.setBinding(subjectId, binding);
    ref.read(sourceOverrideVersionProvider(subjectId).notifier).bump();
    ref.invalidateSelf();
  }

  /// Convenience wrapper around [setManualBinding] that extracts
  /// [mediaCandidateId] from [candidate].
  Future<void> bindCandidate({
    required String sourceId,
    required MediaCandidate candidate,
    required String customQuery,
  }) {
    final effectiveQuery = customQuery.trim().isNotEmpty
        ? customQuery.trim()
        : subjectName;
    return setManualBinding(
      SourceManualBinding(
        sourceId: sourceId,
        candidateId: mediaCandidateId(candidate),
        candidateTitle: candidate.title,
        customQuery: effectiveQuery,
      ),
    );
  }

  /// Clears any manual binding for [sourceId] and reloads episodes using
  /// automatic title matching.
  Future<void> clearManualBinding(String sourceId) async {
    final storage = await ref.read(sourceOverrideStorageProvider.future);
    await storage.clearBinding(subjectId, sourceId);
    ref.read(sourceOverrideVersionProvider(subjectId).notifier).bump();
    ref.invalidateSelf();
  }

  /// Persists a per-source episode number [offset] (`0` resets) and notifies
  /// watchers immediately without re-fetching network scrapers.
  Future<void> setEpisodeOffset(String sourceId, int offset) async {
    final storage = await ref.read(sourceOverrideStorageProvider.future);
    await storage.setEpisodeOffset(subjectId, sourceId, offset);
    ref.read(sourceOverrideVersionProvider(subjectId).notifier).bump();
  }

  List<String> _buildFallbackQueries(
    String primaryName,
    SubjectDetail? detail,
  ) {
    if (detail == null) return const [];
    final primaryTrimmed = primaryName.trim();
    final seen = <String>{if (primaryTrimmed.isNotEmpty) primaryTrimmed};
    final queries = <String>[];

    final originalName = detail.name.trim();
    if (originalName.isNotEmpty && seen.add(originalName)) {
      queries.add(originalName);
    }

    var aliasCount = 0;
    for (final rawAlias in detail.aliases) {
      if (aliasCount >= _maxFallbackAliases) break;
      final alias = rawAlias.trim();
      if (alias.isEmpty || alias == primaryTrimmed) continue;
      if (seen.add(alias)) {
        queries.add(alias);
        aliasCount++;
      }
    }
    return queries;
  }

  List<String> _buildAllTargetTitles(
    String primaryName,
    SubjectDetail? detail,
  ) {
    final seen = <String>{};
    final titles = <String>[];

    void addTitle(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        titles.add(trimmed);
      }
    }

    addTitle(primaryName);
    if (detail != null) {
      addTitle(detail.nameCn);
      addTitle(detail.name);
      for (final alias in detail.aliases) {
        addTitle(alias);
      }
    }
    return titles;
  }

  Future<List<MergedEpisode>> _fetchFromSource({
    required MediaSource source,
    required String subjectName,
    required int subjectId,
    required SourceManualBinding? binding,
    required List<String> fallbackQueries,
    required List<String> allTargetTitles,
  }) async {
    try {
      if (binding != null) {
        final query = binding.customQuery.trim().isNotEmpty
            ? binding.customQuery.trim()
            : subjectName;
        final candidates = await source.search(query, subjectId: subjectId);
        MediaCandidate? selected;
        for (final candidate in candidates) {
          if (_matchesCandidateId(candidate, binding.candidateId)) {
            selected = candidate;
            break;
          }
        }
        selected ??= matchBestAcrossQueries(candidates, [
          if (binding.candidateTitle.trim().isNotEmpty)
            binding.candidateTitle.trim(),
          query,
          ...allTargetTitles,
        ]);
        if (selected == null) return const [];
        final episodes = await source.listEpisodes(selected);
        return episodes
            .map((e) => MergedEpisode(episode: e, sourceId: source.id))
            .toList();
      }

      final initialCandidates = await source.search(
        subjectName,
        subjectId: subjectId,
      );
      MediaCandidate? best = matchBestAcrossQueries(
        initialCandidates,
        allTargetTitles,
      );

      if (best == null && fallbackQueries.isNotEmpty) {
        for (final fallbackQuery in fallbackQueries) {
          final retryCandidates = await source.search(
            fallbackQuery,
            subjectId: subjectId,
          );
          best = matchBestAcrossQueries(retryCandidates, allTargetTitles);
          if (best != null) break;
        }
      }

      if (best == null) return const [];
      final episodes = await source.listEpisodes(best);
      return episodes
          .map((e) => MergedEpisode(episode: e, sourceId: source.id))
          .toList();
    } catch (_) {
      // A single source's network/parse failure must not prevent other
      // sources' results from being shown, and must not surface as a
      // distinct error state -- see design doc "错误处理".
      return const [];
    }
  }
}
