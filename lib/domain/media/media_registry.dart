// lib/domain/media/media_registry.dart
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/agedm/agedm_api.dart';
import '../../data/agedm/agedm_models.dart';
import '../../data/anime1/anime1_api.dart';
import '../../data/anime1/anime1_models.dart';
import '../../data/dilidili/dilidili_api.dart';
import '../../data/dilidili/dilidili_models.dart';
import '../../data/omofun/omofun_api.dart';
import '../../data/omofun/omofun_models.dart';
import '../../data/rss/rss_media_source.dart';
import '../../data/settings/media_source_preferences_storage.dart';
import '../../data/xifan/xifan_api.dart';
import '../../data/xifan/xifan_models.dart';
import '../../data/yinghua/yinghua_api.dart';
import '../../data/yinghua/yinghua_models.dart';
import '../../platform/platform_info.dart';
import 'media_source.dart';

part 'media_registry.g.dart';

/// Adapts the existing, unchanged [Anime1Api] to the shared [MediaSource]
/// interface. Downcasts the abstract [MediaCandidate]/[MediaEpisode]
/// parameters it receives back to [Anime1Category]/[Anime1Episode] --
/// safe because [SubjectEpisodesController] only ever passes this source
/// candidates/episodes that this same source itself produced.
class Anime1MediaSource implements MediaSource {
  Anime1MediaSource(this._api);
  final Anime1Api _api;

  @override
  String get id => 'anime1';

  @override
  String get displayName => 'anime1.me';

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) =>
      _api.searchCategories(title);

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) =>
      _api.fetchCategoryEpisodes((candidate as Anime1Category).id);

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(
    MediaEpisode episode,
  ) async => [
    await _api.resolvePlaybackUrl((episode as Anime1Episode).pageUrl),
  ];
}

/// Adapts [XifanApi] to the shared [MediaSource] interface. See
/// [Anime1MediaSource]'s doc comment for the downcast-safety rationale.
class XifanMediaSource implements MediaSource {
  XifanMediaSource(this._api);
  final XifanApi _api;

  @override
  String get id => 'xifan';

  @override
  String get displayName => '稀饭动漫';

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) =>
      _api.search(title);

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) =>
      _api.listEpisodes(candidate as XifanBangumi);

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(MediaEpisode episode) =>
      _api.resolvePlaybackUrl(episode as XifanEpisode);
}

/// Adapts [YinghuaApi] to the shared [MediaSource] interface. See
/// [Anime1MediaSource]'s doc comment for the downcast-safety rationale.
class YinghuaMediaSource implements MediaSource {
  YinghuaMediaSource(this._api);
  final YinghuaApi _api;

  @override
  String get id => 'yinghua';

  @override
  String get displayName => '樱花动漫';

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) =>
      _api.search(title);

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) =>
      _api.listEpisodes((candidate as YinghuaBangumi).id);

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(MediaEpisode episode) =>
      _api.resolvePlaybackUrl((episode as YinghuaEpisode).playPageUrls);
}

/// Adapts [DilidiliApi] to the shared [MediaSource] interface. See
/// [Anime1MediaSource]'s doc comment for the downcast-safety rationale.
class DilidiliMediaSource implements MediaSource {
  DilidiliMediaSource(this._api);
  final DilidiliApi _api;

  @override
  String get id => 'dilidili';

  @override
  String get displayName => '嘀哩嘀哩';

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) =>
      _api.search(title);

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) =>
      _api.listEpisodes((candidate as DilidiliAnime).slug);

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(MediaEpisode episode) =>
      _api.resolvePlaybackUrl((episode as DilidiliEpisode).watchPageUrl);
}

/// Adapts [AgedmApi] to the shared [MediaSource] interface. See
/// [Anime1MediaSource]'s doc comment for the downcast-safety rationale.
class AgedmMediaSource implements MediaSource {
  AgedmMediaSource(this._api);
  final AgedmApi _api;

  @override
  String get id => 'agedm';

  @override
  String get displayName => 'AGE动漫';

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) =>
      _api.search(title);

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) =>
      _api.listEpisodes((candidate as AgedmAnime).id);

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(MediaEpisode episode) =>
      _api.resolvePlayback(episode as AgedmEpisode);
}

/// Adapts [OmofunApi] to the shared [MediaSource] interface. See
/// [Anime1MediaSource]'s doc comment for the downcast-safety rationale.
class OmofunMediaSource implements MediaSource {
  OmofunMediaSource(this._api);
  final OmofunApi _api;

  @override
  String get id => omofunSourceId;

  @override
  String get displayName => 'OmoFun';

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) =>
      _api.search(title);

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) =>
      _api.listEpisodes((candidate as OmofunCandidate).vodId);

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(MediaEpisode episode) =>
      _api.resolvePlayback(episode as OmofunEpisode);
}

@riverpod
List<MediaSource> allMediaSources(Ref ref) {
  final platform = ref.watch(platformInfoProvider);
  final sources = [
    Anime1MediaSource(ref.watch(anime1ApiProvider)),
    XifanMediaSource(ref.watch(xifanApiProvider)),
    AgedmMediaSource(ref.watch(agedmApiProvider)),
    OmofunMediaSource(ref.watch(omofunApiProvider)),
    DilidiliMediaSource(ref.watch(dilidiliApiProvider)),
    if (supportsDesktopTorrentSidecar(platform.os))
      ref.watch(mikanRssMediaSourceProvider),
    YinghuaMediaSource(ref.watch(yinghuaApiProvider)),
  ];
  final preferences =
      ref.watch(mediaSourcePreferencesProvider).value ??
      MediaSourcePreferences.defaults();
  final byId = {for (final source in sources) source.id: source};
  return [for (final id in preferences.orderedSourceIds) ?byId[id]];
}

@riverpod
List<MediaSource> mediaSources(Ref ref) {
  final preferences =
      ref.watch(mediaSourcePreferencesProvider).value ??
      MediaSourcePreferences.defaults();
  return ref
      .watch(allMediaSourcesProvider)
      .where((source) => !preferences.disabledSourceIds.contains(source.id))
      .toList();
}
