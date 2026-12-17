import '../../data/rss/rss_media_source.dart';
import '../../data/subject/subject_episode_models.dart';
import 'subject_episodes_controller.dart';

const _resolutionNumbers = {360, 480, 720, 848, 1080, 1440, 1920, 2160};

final _cjkSpecialPattern = RegExp(
  r'总集篇|總集篇|特别篇|特別篇|番外|剧场版|劇場版|特典|预告|預告|小剧场|小劇場',
);

final _latinSpecialPattern = RegExp(
  r'(?:^|[^a-zA-Z])(?:sp|ova|oad|oav|pv|cm|ncop|nced)\s*\d{0,3}(?=$|[^a-zA-Z])',
  caseSensitive: false,
);

final _standaloneOpEdPattern = RegExp(
  r'^(?:\[|【)?\s*(?:op|ed)\s*\d{0,2}\s*(?:\]|】)?$',
  caseSensitive: false,
);

final _chineseOrdinalEpisodePattern = RegExp(r'第\s*(\d{1,4})\s*[集话話回幕]');

final _latinEpisodePattern = RegExp(
  r'(?:^|[^a-zA-Z])(?:s\d{1,2}\s*)?(?:episode|ep|e)(?:\.\s*|\s+)?(\d{1,4})(?=$|[^a-zA-Z0-9.])',
  caseSensitive: false,
);

final _suffixedChineseEpisodePattern = RegExp(
  r'(?:^|[^\d.])(\d{1,4})\s*[集话話回](?=$|[^\d])',
);

final _bracketedEpisodePattern = RegExp(
  r'[\[【]\s*(\d{1,4})(?:v\d{1,2})?\s*[\]】]',
  caseSensitive: false,
);

final _bareNumericEpisodePattern = RegExp(
  r'^(\d{1,4})(?:v\d{1,2})?$',
  caseSensitive: false,
);

bool _isSpecialOrExtraTitle(String trimmed) =>
    _cjkSpecialPattern.hasMatch(trimmed) ||
    _latinSpecialPattern.hasMatch(trimmed) ||
    _standaloneOpEdPattern.hasMatch(trimmed);

/// Extracts an integer main-story episode number from a scraper episode [title]
/// (e.g. `第05集`, `05`, `第5话`, `EP05`, `葬送的芙莉蓮 [05]`), returning `null` for
/// specials (`SP`, `OVA`, `PV`, `总集篇`, `剧场版`), decimal recaps (`6.5`), or
/// pure text titles.
int? parseMainEpisodeNumber(String title) {
  final trimmed = title.trim();
  if (trimmed.isEmpty || _isSpecialOrExtraTitle(trimmed)) return null;

  final chineseMatch = _chineseOrdinalEpisodePattern.firstMatch(trimmed);
  if (chineseMatch != null) {
    return int.tryParse(chineseMatch.group(1)!);
  }

  final latinMatch = _latinEpisodePattern.firstMatch(trimmed);
  if (latinMatch != null) {
    return int.tryParse(latinMatch.group(1)!);
  }

  final suffixedMatch = _suffixedChineseEpisodePattern.firstMatch(trimmed);
  if (suffixedMatch != null) {
    return int.tryParse(suffixedMatch.group(1)!);
  }

  final bracketMatch = _bracketedEpisodePattern.firstMatch(trimmed);
  if (bracketMatch != null) {
    final value = int.tryParse(bracketMatch.group(1)!);
    if (value != null && !_resolutionNumbers.contains(value)) {
      return value;
    }
  }

  final bareMatch = _bareNumericEpisodePattern.firstMatch(trimmed);
  if (bareMatch != null) {
    final value = int.tryParse(bareMatch.group(1)!);
    if (value != null && !_resolutionNumbers.contains(value)) {
      return value;
    }
  }

  return null;
}

int? _extractMainSubjectEpisodeNumber(SubjectEpisode episode) {
  if (episode.type != 'MAIN') return null;

  final rawEp = episode.ep?.trim();
  if (rawEp != null && rawEp.isNotEmpty) {
    final parsedEp = num.tryParse(rawEp);
    if (parsedEp != null) {
      if (parsedEp % 1 != 0) return null;
      if (parsedEp == 0 && episode.sort > 0 && episode.sort % 1 == 0) {
        return episode.sort.toInt();
      }
      return parsedEp.toInt();
    }
  }

  if (episode.sort % 1 == 0) {
    return episode.sort.toInt();
  }
  return null;
}

int? _extractRssTargetEpisodeNumber(SubjectEpisode episode) {
  final mainNum = _extractMainSubjectEpisodeNumber(episode);
  if (mainNum != null) return mainNum;

  final rawEp = episode.ep?.trim();
  if (rawEp != null && rawEp.isNotEmpty) {
    final parsedEp = num.tryParse(rawEp);
    if (parsedEp != null && parsedEp % 1 == 0) {
      return parsedEp.toInt();
    }
  }
  if (episode.sort % 1 == 0) {
    return episode.sort.toInt();
  }
  return null;
}

class _SourceIndexEntry {
  const _SourceIndexEntry({
    required this.episodes,
    required this.rssByNumber,
    required this.parsedByNumber,
    required this.usesParsedNumbers,
  });

  final List<MergedEpisode> episodes;
  final Map<int, MergedEpisode>? rssByNumber;
  final Map<int, MergedEpisode> parsedByNumber;
  final bool usesParsedNumbers;
}

/// A reusable, precomputed view over a scraper result set that answers
/// "which sources have an episode for grid position N (or [SubjectEpisode])?"
/// in O(sources) per lookup.
class EpisodeSourceIndex {
  const EpisodeSourceIndex._(this._sources, this._sourceOffsets);

  final Map<String, _SourceIndexEntry> _sources;
  final Map<String, int> _sourceOffsets;

  factory EpisodeSourceIndex.from(
    List<MergedEpisode> allMerged, {
    Map<String, int> sourceOffsets = const {},
  }) {
    final bySource = <String, List<MergedEpisode>>{};
    final rssBySource = <String, Map<int, MergedEpisode>>{};

    for (final merged in allMerged) {
      bySource.putIfAbsent(merged.sourceId, () => []).add(merged);

      final episode = merged.episode;
      if (episode is RssEpisode) {
        rssBySource
            .putIfAbsent(merged.sourceId, () => {})
            .putIfAbsent(episode.episodeNumber, () => merged);
      }
    }

    final sources = <String, _SourceIndexEntry>{};
    for (final entry in bySource.entries) {
      final sourceId = entry.key;
      final episodes = entry.value;
      final rssMap = rssBySource[sourceId];
      if (rssMap != null) {
        sources[sourceId] = _SourceIndexEntry(
          episodes: episodes,
          rssByNumber: rssMap,
          parsedByNumber: const {},
          usesParsedNumbers: false,
        );
        continue;
      }

      final parsedByNumber = <int, MergedEpisode>{};
      var parsedCount = 0;
      var nonSpecialCount = 0;
      for (final merged in episodes) {
        final rawTitle = merged.episode.title.trim();
        if (rawTitle.isEmpty || _isSpecialOrExtraTitle(rawTitle)) {
          continue;
        }
        nonSpecialCount++;
        final number = parseMainEpisodeNumber(rawTitle);
        if (number != null) {
          parsedCount++;
          parsedByNumber.putIfAbsent(number, () => merged);
        }
      }

      sources[sourceId] = _SourceIndexEntry(
        episodes: episodes,
        rssByNumber: null,
        parsedByNumber: parsedByNumber,
        usesParsedNumbers:
            parsedCount > 0 && parsedCount * 2 >= nonSpecialCount,
      );
    }

    return EpisodeSourceIndex._(sources, sourceOffsets);
  }

  /// Every source's best match for grid position [ordinalIndex] (0-based) and
  /// optional [episode] metadata.
  List<MergedEpisode> matchesAt(int ordinalIndex, {SubjectEpisode? episode}) {
    final matches = <MergedEpisode>[];
    final mainEpNum = episode == null
        ? null
        : _extractMainSubjectEpisodeNumber(episode);

    for (final entry in _sources.entries) {
      final sourceId = entry.key;
      final info = entry.value;
      final offset = _sourceOffsets[sourceId] ?? 0;

      final rssByNumber = info.rssByNumber;
      if (rssByNumber != null) {
        final targetEpNum = episode != null
            ? (_extractRssTargetEpisodeNumber(episode) ?? (ordinalIndex + 1))
            : (ordinalIndex + 1);
        final byNumber = rssByNumber[targetEpNum + offset];
        if (byNumber != null) {
          matches.add(byNumber);
        }
        continue;
      }

      if (info.usesParsedNumbers && mainEpNum != null) {
        final byNumber = info.parsedByNumber[mainEpNum + offset];
        if (byNumber != null) {
          matches.add(byNumber);
        }
        continue;
      }

      final targetIndex = ordinalIndex + offset;
      if (targetIndex >= 0 && targetIndex < info.episodes.length) {
        matches.add(info.episodes[targetIndex]);
      }
    }

    return matches;
  }
}

/// Convenience wrapper for a single lookup. If you are looking up many
/// ordinals against the same [allMerged], build one [EpisodeSourceIndex]
/// instead -- this rebuilds the grouping every call.
List<MergedEpisode> matchEpisodeSources({
  required int ordinalIndex,
  required List<MergedEpisode> allMerged,
  SubjectEpisode? episode,
  Map<String, int> sourceOffsets = const {},
}) => EpisodeSourceIndex.from(
  allMerged,
  sourceOffsets: sourceOffsets,
).matchesAt(ordinalIndex, episode: episode);
