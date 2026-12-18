import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/media/media_source.dart';
import '../../domain/media/title_parser.dart';
import '../settings/playback_preferences_storage.dart';
import '../torrent/rqbit_engine.dart';
import '../torrent/torrent_playback_source.dart';
import 'mikan_subject_locator.dart';
import 'mikan_subject_mapping_repository.dart';
import 'rss_parser.dart';

part 'rss_media_source.g.dart';

/// Configuration for one instance of the generic RSS BT media source.
///
/// Mirrors upstream Animeko's `rss` factory: [searchUrl] is a template with
/// a `{keyword}` placeholder.
class RssSourceConfig {
  const RssSourceConfig({
    required this.name,
    required this.searchUrl,
    required this.iconUrl,
    this.subjectSearchUrl,
    this.bangumiFeedUrl,
  });

  final String name;
  final String searchUrl;
  final String iconUrl;

  /// Template with a `{keyword}` placeholder for this source's *subject*
  /// (条目) search page -- an HTML page, not a feed. Only Mikan has one; it
  /// is consumed by `MikanSubjectLocator` (see [mikanSubjectLocator]) to
  /// resolve a Bangumi subjectId to this source's own subject id. Null for
  /// sources that only offer keyword search.
  final String? subjectSearchUrl;

  /// Template with a `{bangumiId}` placeholder for this source's complete
  /// per-subject feed. When non-null AND the subject mapping resolves,
  /// [RssMediaSource.search] fetches this instead of [searchUrl] -- a
  /// keyword search only returns releases whose *torrent title* contains
  /// every whitespace-separated part of the keyword, which silently drops
  /// whole subtitle groups (design doc "背景与问题"). Null for sources with
  /// no per-subject feed, whose behavior is then unchanged.
  final String? bangumiFeedUrl;
}

/// Mikan's 条目 (subject) search page template, shared by
/// [mikanRssSourceConfig] and the [mikanSubjectLocator] provider so neither
/// has to null-assert the other's copy.
const _mikanSubjectSearchUrl =
    'https://mikanani.me/Home/Search?searchstr={keyword}';

const mikanRssSourceConfig = RssSourceConfig(
  name: 'mikan',
  // mikanani.me is Mikan's official domain. An earlier revision pointed at
  // the `mikan.tangbai.cc` mirror, which turned out to be unreachable from
  // some networks (it never responds, unlike a clean DNS/TLS failure). The
  // official domain uses the exact same `/RSS/Search?searchstr=` endpoint
  // and RSS/torrent XML shape, so this is a drop-in swap.
  searchUrl: 'https://mikanani.me/RSS/Search?searchstr={keyword}',
  subjectSearchUrl: _mikanSubjectSearchUrl,
  bangumiFeedUrl: 'https://mikanani.me/RSS/Bangumi?bangumiId={bangumiId}',
  iconUrl: 'https://mikanani.me/favicon.ico',
);

/// One parsed BT release: the raw RSS item plus its parsed title metadata.
class RssRelease {
  const RssRelease({required this.item, required this.parsed});

  final RssItem item;
  final ParsedTitle parsed;
}

/// Groups raw RSS items by episode number, discarding items whose title
/// could not be parsed into an [EpisodeRange]. A single malformed item is
/// skipped via try/catch so it never prevents the rest of the feed from
/// being grouped. Ranged releases (e.g. episodes 07-10) are expanded so the
/// same release appears under every covered episode number.
Map<int, List<RssRelease>> groupByEpisode(List<RssItem> items) {
  final groups = <int, List<RssRelease>>{};
  for (final item in items) {
    try {
      final parsed = parseTitle(item.title);
      final range = parsed.episodeRange;
      if (range == null) continue;
      final release = RssRelease(item: item, parsed: parsed);
      for (final episodeNumber in range.expand()) {
        groups.putIfAbsent(episodeNumber, () => []).add(release);
      }
    } catch (_) {
      continue;
    }
  }
  return groups;
}

/// One subject-level search result: a Mikan RSS search already carries every
/// release for every episode, so all grouping happens once, at search time.
/// [listEpisodes] and [resolvePlayback] on the eventual RssMediaSource only
/// ever read from [groups]; they issue no further network requests.
class RssSeriesCandidate implements MediaCandidate {
  const RssSeriesCandidate({
    required this.sourceId,
    required this.title,
    required this.groups,
    this.subjectId,
  });

  @override
  final String sourceId;
  @override
  final String title;
  final Map<int, List<RssRelease>> groups;
  final int? subjectId;
}

class RssEpisode implements MediaEpisode {
  const RssEpisode({
    required this.sourceId,
    required this.title,
    required this.episodeNumber,
    required this.releases,
    this.subjectId,
  });

  @override
  final String sourceId;
  @override
  final String title;
  final int episodeNumber;
  final List<RssRelease> releases;
  final int? subjectId;
}

final _chsTitlePattern = RegExp(
  r'简|简体|简中|(?<![a-zA-Z0-9])(?:chs|gb|jpsc|sc)(?![a-zA-Z0-9])',
  caseSensitive: false,
);

final _chtTitlePattern = RegExp(
  r'繁|繁体|繁中|(?<![a-zA-Z0-9])(?:cht|big5|jptc|tc)(?![a-zA-Z0-9])',
  caseSensitive: false,
);

final _avcTitlePattern = RegExp(
  r'(?<![a-zA-Z0-9])(?:avc|h\.?264|x264)(?![a-zA-Z0-9])',
  caseSensitive: false,
);

final _hevcTitlePattern = RegExp(
  r'(?<![a-zA-Z0-9])(?:hevc|h\.?265|x265)(?![a-zA-Z0-9])',
  caseSensitive: false,
);

final _numericResolutionToken = RegExp(r'^(\d{3,4})p?$', caseSensitive: false);
final _rawTitle4kPattern = RegExp(
  r'(?<![a-zA-Z0-9])(?:2160p|4k|uhd)(?![a-zA-Z0-9])',
  caseSensitive: false,
);
final _rawTitle1440pPattern = RegExp(
  r'(?<![a-zA-Z0-9])(?:1440p|2k|qhd)(?![a-zA-Z0-9])',
  caseSensitive: false,
);
final _rawTitle1080pPattern = RegExp(
  r'(?<![a-zA-Z0-9])1080p(?![a-zA-Z0-9])',
  caseSensitive: false,
);
final _rawTitle720pPattern = RegExp(
  r'(?<![a-zA-Z0-9])720p(?![a-zA-Z0-9])',
  caseSensitive: false,
);
final _rawTitle480pPattern = RegExp(
  r'(?<![a-zA-Z0-9])480p(?![a-zA-Z0-9])',
  caseSensitive: false,
);

/// Generic RSS BT media source, driven by a template [RssSourceConfig].
///
/// A single RSS search already returns every release for every episode, so
/// all parsing/grouping happens once inside [search]. [listEpisodes] and
/// [resolvePlayback] only ever read from the cached [RssSeriesCandidate],
/// issuing no further network requests.
class RssMediaSource implements MediaSource {
  RssMediaSource(
    this.config,
    this._dio,
    this._engine, {
    MikanSubjectLocator? locator,
    MikanSubjectMappingRepository? mappingRepository,
    PlaybackPreferencesStorage? preferencesStorage,
    Future<PlaybackPreferencesStorage?> Function()? loadPreferences,
  }) : assert(
         (locator == null) == (mappingRepository == null),
         'locator and mappingRepository are an all-or-nothing pair: the '
         'per-subject feed is only used when both are present, so passing '
         'just one silently reverts every search to the lossy keyword '
         'search with no error anywhere.',
       ),
       _locator = locator,
       _mappings = mappingRepository,
       _preferencesStorage = preferencesStorage,
       _loadPreferences = loadPreferences;

  final RssSourceConfig config;
  final Dio _dio;
  final RqbitEngine _engine;

  /// Both null for RSS sources that have no per-subject feed (see
  /// [RssSourceConfig.bangumiFeedUrl]) and in tests that only exercise the
  /// keyword-search path.
  final MikanSubjectLocator? _locator;
  final MikanSubjectMappingRepository? _mappings;
  final PlaybackPreferencesStorage? _preferencesStorage;
  final Future<PlaybackPreferencesStorage?> Function()? _loadPreferences;

  /// Parses a resolution label (such as `'2160p'`, `'4k'`, `'1440p'`,
  /// `'1080p'`, `'720p'`, `'480p'`) into a comparable vertical pixel count,
  /// returning `0` when unknown.
  static int parseResolution(String? resolution, {String? rawTitle}) {
    final fromToken = _parseResolutionToken(resolution);
    if (fromToken > 0) return fromToken;
    if (rawTitle != null && rawTitle.isNotEmpty) {
      if (_rawTitle4kPattern.hasMatch(rawTitle)) return 2160;
      if (_rawTitle1440pPattern.hasMatch(rawTitle)) return 1440;
      if (_rawTitle1080pPattern.hasMatch(rawTitle)) return 1080;
      if (_rawTitle720pPattern.hasMatch(rawTitle)) return 720;
      if (_rawTitle480pPattern.hasMatch(rawTitle)) return 480;
    }
    return 0;
  }

  static int _parseResolutionToken(String? resolution) {
    if (resolution == null) return 0;
    final normalized = resolution.trim().toLowerCase();
    if (normalized.isEmpty) return 0;
    switch (normalized) {
      case '2160p':
      case '2160':
      case '4k':
      case 'uhd':
        return 2160;
      case '1440p':
      case '1440':
      case '2k':
      case 'qhd':
        return 1440;
      case '1080p':
      case '1080':
      case 'fhd':
        return 1080;
      case '720p':
      case '720':
      case 'hd':
        return 720;
      case '480p':
      case '480':
        return 480;
    }
    final match = _numericResolutionToken.firstMatch(normalized);
    if (match != null) {
      return int.tryParse(match.group(1)!) ?? 0;
    }
    return 0;
  }

  @override
  String get id => config.name;

  @override
  String get displayName => config.name;

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) async {
    final keywordUrl = _keywordSearchUrl(title);
    final feedUrl = await _resolveFeedUrl(title, subjectId);

    var items = const <RssItem>[];
    if (feedUrl != keywordUrl) {
      items = await _tryFetchItems(feedUrl);
    }
    // An empty per-bangumi feed means the mapping is stale (Mikan retired
    // that bangumiId) or the endpoint changed. Cached positive mappings
    // never expire and nothing ever deletes them, so without this retry the
    // source would silently contribute nothing for that subject forever.
    // The keyword search is lossy, but it beats contributing nothing.
    if (items.isEmpty) {
      final response = await _dio.get<String>(keywordUrl);
      items = parseRssFeed(response.data ?? '');
    }
    final groups = groupByEpisode(items);

    return [
      RssSeriesCandidate(
        sourceId: config.name,
        title: title,
        groups: groups,
        subjectId: subjectId,
      ),
    ];
  }

  /// The feed's items, or an empty list when the request fails or the body
  /// is unparseable. Only ever used for the *optional* per-bangumi feed:
  /// [search] treats an empty result as "retry the keyword search", so a
  /// failure here degrades instead of failing the source. A throw on the
  /// keyword request itself is deliberately left to propagate.
  Future<List<RssItem>> _tryFetchItems(String url) async {
    try {
      final response = await _dio.get<String>(url);
      return parseRssFeed(response.data ?? '');
    } catch (_) {
      return const [];
    }
  }

  /// The complete per-subject feed when this source has one and the subject
  /// mapping resolves, else today's keyword search. Both paths return the
  /// same RSS shape, so everything downstream is unchanged.
  Future<String> _resolveFeedUrl(String title, int? subjectId) async {
    final bangumiFeedUrl = config.bangumiFeedUrl;
    final locator = _locator;
    final mappings = _mappings;
    if (subjectId == null ||
        bangumiFeedUrl == null ||
        locator == null ||
        mappings == null) {
      return _keywordSearchUrl(title);
    }

    final bangumiId = await _resolveBangumiId(
      subjectId: subjectId,
      nameCn: title,
      locator: locator,
      mappings: mappings,
    );
    if (bangumiId == null) return _keywordSearchUrl(title);
    return bangumiFeedUrl.replaceAll('{bangumiId}', '$bangumiId');
  }

  String _keywordSearchUrl(String title) =>
      config.searchUrl.replaceAll('{keyword}', Uri.encodeQueryComponent(title));

  /// Cache first, then the locator, whose answer is written back only when it
  /// was *conclusive*. Returns null on ANY problem: a mapping is an
  /// optimization, never a precondition, so a broken cache or an unlocatable
  /// subject must degrade to keyword search rather than fail the source
  /// (design doc "错误处理").
  ///
  /// [MikanLocateOutcome.undetermined] is deliberately not persisted: a
  /// stored `null` means "confirmed absent from Mikan" and is honoured for
  /// [MikanSubjectMappingRepository.negativeTtl], so caching one transient
  /// network failure would pin the subject to the lossy keyword search for
  /// 7 days -- and nothing ever deletes a mapping row, so the network
  /// recovering would not help. Not caching it costs at most a re-resolve on
  /// the next visit.
  Future<int?> _resolveBangumiId({
    required int subjectId,
    required String nameCn,
    required MikanSubjectLocator locator,
    required MikanSubjectMappingRepository mappings,
  }) async {
    try {
      final cached = await mappings.lookup(subjectId);
      if (cached != null) return cached.bangumiId;

      // Null when the subject was never cached locally, in which case the
      // locator simply skips its Japanese-name keyword candidate.
      final nameJp = await mappings.readJapaneseName(subjectId);
      final resolved = await locator.resolveBangumiId(
        subjectId: subjectId,
        nameCn: nameCn,
        nameJp: nameJp,
      );
      if (resolved.outcome != MikanLocateOutcome.undetermined) {
        // A failed cache write must not discard an answer we already paid
        // 1-6 HTTP requests for; worst case the next visit re-resolves it.
        try {
          await mappings.save(subjectId, resolved.bangumiId);
        } catch (_) {
          // Intentionally ignored -- see above.
        }
      }
      // Null for both `absent` and `undetermined`: either way *this* call
      // falls back to the keyword search.
      return resolved.bangumiId;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) async {
    final rssCandidate = candidate as RssSeriesCandidate;
    final episodeNumbers = rssCandidate.groups.keys.toList()..sort();
    return [
      for (final episodeNumber in episodeNumbers)
        RssEpisode(
          sourceId: config.name,
          title: '第 $episodeNumber 集',
          episodeNumber: episodeNumber,
          releases: rssCandidate.groups[episodeNumber]!,
          subjectId: rssCandidate.subjectId,
        ),
    ];
  }

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(
    MediaEpisode episode,
  ) async {
    final rssEpisode = episode as RssEpisode;
    final prefs = _preferencesStorage ?? await _tryLoadPreferences();
    final subjectId = rssEpisode.subjectId;
    final preferredSubgroup = subjectId != null
        ? prefs?.getPreferredSubgroup(subjectId)
        : null;
    final preferredLang = prefs?.preferredSubtitleLang ?? 'any';
    final preferredCodec = prefs?.preferredCodec ?? 'any';
    final preferredResolution = prefs?.preferredResolution ?? 'auto';
    final targetRes = preferredResolution == 'auto'
        ? 0
        : parseResolution(preferredResolution);

    final sortedReleases = [...rssEpisode.releases]
      ..sort((a, b) {
        final subgroupDiff = _subgroupScore(
          b,
          preferredSubgroup,
        ).compareTo(_subgroupScore(a, preferredSubgroup));
        if (subgroupDiff != 0) return subgroupDiff;

        final langDiff = _subtitleScore(
          b,
          preferredLang,
        ).compareTo(_subtitleScore(a, preferredLang));
        if (langDiff != 0) return langDiff;

        final codecDiff = _codecScore(
          b,
          preferredCodec,
        ).compareTo(_codecScore(a, preferredCodec));
        if (codecDiff != 0) return codecDiff;

        final resA = parseResolution(
          a.parsed.resolution,
          rawTitle: a.item.title,
        );
        final resB = parseResolution(
          b.parsed.resolution,
          rawTitle: b.item.title,
        );

        if (targetRes > 0) {
          final matchA = resA == targetRes ? 1 : 0;
          final matchB = resB == targetRes ? 1 : 0;
          if (matchA != matchB) return matchB.compareTo(matchA);
        }

        return resB.compareTo(resA);
      });

    return [
      for (final release in sortedReleases)
        // Reuse the RSS Dio (already proxy-aware and timeout-bounded, see
        // `mikanRssDio` below) to fetch the `.torrent` bytes: the download
        // URL is on the same host as the search feed, so it needs the same
        // proxy/timeout handling -- a fresh unconfigured `Dio()` would
        // silently bypass the user's proxy and could hang forever.
        TorrentPlaybackSource(
          release: release,
          engine: _engine,
          dio: _dio,
          episodeNumber: rssEpisode.episodeNumber,
        ),
    ];
  }

  Future<PlaybackPreferencesStorage?> _tryLoadPreferences() async {
    final loader = _loadPreferences;
    if (loader == null) return null;
    try {
      return await loader();
    } catch (_) {
      return null;
    }
  }

  static int _subgroupScore(RssRelease release, String? preferredSubgroup) {
    if (preferredSubgroup == null) return 0;
    final target = preferredSubgroup.trim().toLowerCase();
    if (target.isEmpty) return 0;
    final alliance = release.parsed.alliance.trim().toLowerCase();
    if (alliance == target) return 1;
    final titleLower = release.item.title.toLowerCase();
    if (titleLower.contains('[$target]') || titleLower.contains('【$target】')) {
      return 1;
    }
    return 0;
  }

  static int _subtitleScore(RssRelease release, String preferredLang) {
    if (preferredLang != 'chs' && preferredLang != 'cht') return 0;
    final hasChs =
        release.parsed.subtitleLanguages.contains('简体') ||
        _chsTitlePattern.hasMatch(release.item.title);
    final hasCht =
        release.parsed.subtitleLanguages.contains('繁体') ||
        _chtTitlePattern.hasMatch(release.item.title);
    if (preferredLang == 'chs') {
      if (hasChs) return 2;
      if (hasCht) return 0;
      return 1;
    }
    if (hasCht) return 2;
    if (hasChs) return 0;
    return 1;
  }

  static int _codecScore(RssRelease release, String preferredCodec) {
    if (preferredCodec != 'avc' && preferredCodec != 'hevc') return 0;
    final hasAvc = _avcTitlePattern.hasMatch(release.item.title);
    final hasHevc = _hevcTitlePattern.hasMatch(release.item.title);
    if (preferredCodec == 'avc') {
      if (hasAvc) return 2;
      if (hasHevc) return 0;
      return 1;
    }
    if (hasHevc) return 2;
    if (hasAvc) return 0;
    return 1;
  }
}

/// Bounded so a single unreachable/hanging Mikan mirror (e.g. a
/// misconfigured proxy that accepts the connection but never completes
/// the TLS handshake) fails within a fixed time instead of blocking
/// [SubjectEpisodesController]'s `Future.wait` forever -- every other
/// registered [MediaSource] is queried concurrently and a single slow
/// source must not stall the whole episode list (see the per-source
/// try/catch in `_fetchFromSource`, which only helps once this call
/// actually throws).
const _mikanConnectTimeout = Duration(seconds: 10);
const _mikanReceiveTimeout = Duration(seconds: 10);

@riverpod
Dio mikanRssDio(Ref ref) {
  final dio = Dio(
    BaseOptions(
      headers: {'User-Agent': 'Mozilla/5.0'},
      connectTimeout: _mikanConnectTimeout,
      receiveTimeout: _mikanReceiveTimeout,
    ),
  );
  return dio;
}

/// Resolves Bangumi subject ids to Mikan bangumi ids for
/// [RssMediaSource.search].
///
/// Deliberately built on the same [mikanRssDio] as the feed requests: the
/// 条目 search page and bangumi pages live on the same host and need the
/// same proxy handling and timeout bounds. Reads the shared
/// [_mikanSubjectSearchUrl] const rather than
/// [mikanRssSourceConfig]'s nullable copy, so no null-assert is needed.
@riverpod
MikanSubjectLocator mikanSubjectLocator(Ref ref) => MikanSubjectLocator(
  ref.watch(mikanRssDioProvider),
  searchUrlTemplate: _mikanSubjectSearchUrl,
);

@riverpod
RssMediaSource mikanRssMediaSource(Ref ref) => RssMediaSource(
  mikanRssSourceConfig,
  ref.watch(mikanRssDioProvider),
  ref.watch(rqbitEngineProvider),
  locator: ref.watch(mikanSubjectLocatorProvider),
  mappingRepository: ref.watch(mikanSubjectMappingRepositoryProvider),
  loadPreferences: () => ref.read(playbackPreferencesStorageProvider.future),
);
