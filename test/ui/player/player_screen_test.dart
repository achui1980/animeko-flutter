// test/ui/player/player_screen_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:animeko_flutter/data/download/downloaded_episode_repository.dart';
import 'package:animeko_flutter/data/play/airplay_cast_channel.dart';
import 'package:animeko_flutter/data/play/anime4k_shader_manager.dart';
import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:animeko_flutter/data/play/desktop_window_channel.dart';
import 'package:animeko_flutter/data/play/dlna_cast_engine.dart';
import 'package:animeko_flutter/data/play/dlna_discovery_service.dart';
import 'package:animeko_flutter/data/play/dlna_models.dart';
import 'package:animeko_flutter/data/play/lan_cast_proxy_server.dart';
import 'package:animeko_flutter/data/play/last_played_episode_storage.dart';
import 'package:animeko_flutter/data/play/now_playing_channel.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/data/torrent/rqbit_engine.dart';
import 'package:animeko_flutter/data/torrent/torrent_playback_source.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:animeko_flutter/domain/download/download_queue_controller.dart';
import 'package:animeko_flutter/domain/download/local_file_playback_source.dart';
import 'package:animeko_flutter/domain/media/media_registry.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/episode_play_controller.dart';
import 'package:animeko_flutter/domain/play/episode_skip_controller.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/domain/subject/subject_episode_progress_controller.dart';
import 'package:animeko_flutter/domain/subject/subject_main_episodes_controller.dart';
import 'package:animeko_flutter/platform/wakelock_service.dart';
import 'package:animeko_flutter/ui/player/cast_device_sheet.dart';
import 'package:animeko_flutter/ui/player/cast_placeholder.dart';
import 'package:animeko_flutter/ui/player/mini_player_overlay.dart';
import 'package:animeko_flutter/ui/player/player_bottom_bar.dart';
import 'package:animeko_flutter/ui/player/player_screen.dart';
import 'package:animeko_flutter/ui/player/player_top_bar.dart';
import 'package:animeko_flutter/ui/player/track_switch_sheet.dart';
import 'package:animeko_flutter/ui/subject/episode_source_grid.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_platform_player.dart';

class _TestEpisode implements MediaEpisode {
  const _TestEpisode(this.sourceId, this.title);

  @override
  final String sourceId;

  @override
  final String title;
}

class _FakeBangumiCoverApi extends BangumiEpisodeCollectionApi {
  _FakeBangumiCoverApi([this._covers = const {}]);
  final Map<int, String> _covers;

  @override
  Future<String?> getSubjectCoverUrl(int subjectId) async => _covers[subjectId];

  @override
  void close() {}
}

class _TestPlaybackSource extends MediaPlaybackSource {
  const _TestPlaybackSource(this.url);

  @override
  final String url;

  @override
  Map<String, String> get headers => const {};
}

class _TestMediaSource implements MediaSource {
  const _TestMediaSource(this.id, this.displayName);

  @override
  final String id;

  @override
  final String displayName;

  @override
  Future<List<MediaCandidate>> search(String title, {int? subjectId}) async =>
      const [];

  @override
  Future<List<MediaEpisode>> listEpisodes(MediaCandidate candidate) async =>
      const [];

  @override
  Future<List<MediaPlaybackSource>> resolvePlayback(
    MediaEpisode episode,
  ) async => [
    _TestPlaybackSource('https://cdn.example.com/${episode.title}.mp4'),
  ];
}

class _StubEpisodePlayController extends EpisodePlayController {
  _StubEpisodePlayController(this._candidates);

  final List<MediaPlaybackSource> _candidates;

  @override
  Future<List<MediaPlaybackSource>> build({
    required MergedEpisode episode,
    required int subjectId,
  }) async => _candidates;
}

class _StubSubjectEpisodesController extends SubjectEpisodesController {
  _StubSubjectEpisodesController(this._episodes);

  final List<MergedEpisode> _episodes;

  @override
  Future<List<MergedEpisode>> build({
    required int subjectId,
    required String subjectName,
  }) async => _episodes;
}

class _StubMainEpisodesController extends SubjectMainEpisodesController {
  _StubMainEpisodesController(this._episodes);

  final List<SubjectEpisode> _episodes;

  @override
  Future<List<SubjectEpisode>> build({required int subjectId}) async =>
      _episodes;
}

class _StubQueueController extends DownloadQueueController {
  @override
  Future<Map<String, DownloadQueueItem>> build() async => const {};

  @override
  void enqueue({
    required int subjectId,
    required String subjectName,
    required MergedEpisode episode,
  }) {}
}

class _PausedQueueController extends DownloadQueueController {
  _PausedQueueController(this.initialItems, this.resumedKeys);

  final Map<String, DownloadQueueItem> initialItems;
  final List<String> resumedKeys;

  @override
  Future<Map<String, DownloadQueueItem>> build() async => initialItems;

  @override
  Future<void> resume(String key) async {
    resumedKeys.add(key);
  }
}

class _FakeLanCastProxyServer implements LanCastProxyServer {
  _FakeLanCastProxyServer({this.baseUrl = 'http://192.168.1.50:54321'});

  final String? baseUrl;
  final List<MediaPlaybackSource> registeredSources = <MediaPlaybackSource>[];

  @override
  Future<String?> registerSource(MediaPlaybackSource source) async {
    registeredSources.add(source);
    final base = baseUrl;
    if (base == null) return null;
    return '$base/cast/token-${registeredSources.length}/stream';
  }

  @override
  Future<void> stop() async {}
}

class _FakeRqbitEngine extends RqbitEngine {
  _FakeRqbitEngine(this.statsByTorrentId);

  final Map<int, TorrentLiveStats> statsByTorrentId;

  @override
  Future<TorrentLiveStats?> getTorrentStats(int torrentId) async =>
      statsByTorrentId[torrentId];
}

class _FakeTorrentPlaybackSource extends MediaPlaybackSource
    implements TorrentPlaybackSource {
  _FakeTorrentPlaybackSource({required this.streamUrl, required int torrentId})
    : _id = torrentId;

  final String streamUrl;
  final int _id;
  bool _prepared = false;

  @override
  int? get torrentId => _prepared ? _id : null;

  @override
  int? get fileIndex => 0;

  @override
  int? get episodeNumber => 1;

  @override
  RqbitEngine get engine => throw UnimplementedError();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  String get url {
    if (!_prepared) {
      throw StateError('url read before prepare()');
    }
    return streamUrl;
  }

  @override
  Map<String, String> get headers => const {};

  @override
  Future<String> prepare() async {
    _prepared = true;
    return streamUrl;
  }

  @override
  Future<void> dispose() async {}
}

class _RecordingProgressController extends SubjectEpisodeProgressController {
  _RecordingProgressController(this.autoMarkedIds);

  final List<int> autoMarkedIds;

  @override
  Future<Map<int, EpisodeWatchStatus>> build(int subjectId) async => const {};

  @override
  Future<void> markWatchedAuto(int episodeId) async {
    autoMarkedIds.add(episodeId);
  }
}

class _FakeAirPlayCastChannel implements AirPlayCastChannel {
  final StreamController<CastEvent> controller =
      StreamController<CastEvent>.broadcast();
  final List<String> preparedUrls = <String>[];
  final List<String> startedUrls = <String>[];
  final List<int> startedPositionsMs = <int>[];
  final List<bool> buttonVisibilityCalls = <bool>[];
  final List<int> seekCallsMs = <int>[];
  int clearPreparedCalls = 0;
  int stopCastCalls = 0;

  @override
  Stream<CastEvent> get events => controller.stream;

  @override
  Future<void> prepareCast({
    required String url,
    required Map<String, String> headers,
  }) async {
    preparedUrls.add(url);
  }

  @override
  Future<void> clearPreparedCast() async {
    clearPreparedCalls++;
  }

  @override
  Future<void> stopCast() async {
    stopCastCalls++;
    // Simulate trailing native deactivated(0) after replaceCurrentItem(nil).
    Future<void>.microtask(() {
      if (!controller.isClosed) {
        controller.add(
          const CastEvent(type: CastEventType.deactivated, lastPositionMs: 0),
        );
      }
    });
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> seek(int positionMs) async {
    seekCallsMs.add(positionMs);
  }

  @override
  Future<void> setButtonFrame({
    required double x,
    required double y,
    required double width,
    required double height,
  }) async {}

  @override
  Future<void> setButtonVisible(bool visible) async {
    buttonVisibilityCalls.add(visible);
  }

  @override
  Future<void> startCast({
    required String url,
    required Map<String, String> headers,
    required int positionMs,
  }) async {
    startedUrls.add(url);
    startedPositionsMs.add(positionMs);
  }

  void dispose() {
    controller.close();
  }
}

class _FakeDlnaDiscoveryService implements DlnaDiscoveryService {
  _FakeDlnaDiscoveryService([this.devices = const []]);

  final List<DlnaDevice> devices;
  int discoverCalls = 0;

  @override
  Stream<List<DlnaDevice>> discover({
    Duration timeout = const Duration(seconds: 4),
  }) {
    discoverCalls++;
    return Stream<List<DlnaDevice>>.value(devices);
  }
}

typedef _DlnaStartCastCall = ({
  DlnaDevice device,
  String url,
  String title,
  int positionMs,
});

class _FakeDlnaCastEngine implements DlnaCastEngine {
  final StreamController<CastEvent> controller =
      StreamController<CastEvent>.broadcast();
  final List<_DlnaStartCastCall> startCastCalls = <_DlnaStartCastCall>[];
  final List<int> seekCallsMs = <int>[];
  int playCalls = 0;
  int pauseCalls = 0;
  int stopCalls = 0;
  Object? startCastError;

  DlnaDevice? _activeDevice;
  int _lastKnownPositionMs = 0;
  bool _disposed = false;

  @override
  Stream<CastEvent> get events => controller.stream;

  @override
  DlnaDevice? get activeDevice => _activeDevice;

  void emit(CastEvent event) {
    if (_disposed || controller.isClosed) return;
    if (event.type == CastEventType.progress && event.positionMs != null) {
      _lastKnownPositionMs = event.positionMs!;
    }
    controller.add(event);
  }

  @override
  Future<void> startCast({
    required DlnaDevice device,
    required String url,
    String title = '',
    int positionMs = 0,
  }) async {
    startCastCalls.add((
      device: device,
      url: url,
      title: title,
      positionMs: positionMs,
    ));
    if (startCastError != null) {
      _activeDevice = null;
      emit(
        CastEvent(
          type: CastEventType.failed,
          reason: 'DLNA 投屏启动失败：$startCastError',
        ),
      );
      throw startCastError!;
    }
    final previous = _activeDevice;
    _activeDevice = device;
    _lastKnownPositionMs = positionMs > 0 ? positionMs : 0;
    if (previous != device) {
      emit(
        CastEvent(
          type: CastEventType.activated,
          deviceName: device.friendlyName,
        ),
      );
    }
  }

  @override
  Future<void> play() async {
    playCalls++;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> seek(int positionMs) async {
    seekCallsMs.add(positionMs);
    _lastKnownPositionMs = positionMs < 0 ? 0 : positionMs;
  }

  @override
  Future<void> stop({bool emitDeactivated = true}) async {
    stopCalls++;
    final previous = _activeDevice;
    final lastPos = _lastKnownPositionMs;
    _activeDevice = null;
    if (previous != null && emitDeactivated) {
      emit(CastEvent(type: CastEventType.deactivated, lastPositionMs: lastPos));
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _activeDevice = null;
    controller.close();
  }
}

class _FakeDesktopWindowChannel extends DesktopWindowChannel {
  _FakeDesktopWindowChannel({bool isSupported = true})
    : super(isSupported: isSupported);

  int enterCalls = 0;
  int exitCalls = 0;
  int dragCalls = 0;
  bool mini = false;

  @override
  Future<void> enterMiniPlayer({
    double width = 420,
    double height = 236,
  }) async {
    if (!isSupported) return;
    enterCalls++;
    mini = true;
  }

  @override
  Future<void> exitMiniPlayer() async {
    if (!isSupported) return;
    exitCalls++;
    mini = false;
  }

  @override
  Future<void> startWindowDrag() async {
    if (!isSupported) return;
    dragCalls++;
  }

  @override
  Future<bool> isMiniPlayer() async => mini;
}

class _FakeNowPlayingChannel extends NowPlayingChannel {
  _FakeNowPlayingChannel({bool isSupported = true})
    : super(isSupported: isSupported);

  final StreamController<NowPlayingRemoteEvent> remoteEvents =
      StreamController<NowPlayingRemoteEvent>.broadcast();
  final List<NowPlayingMetadata> metadataHistory = <NowPlayingMetadata>[];
  int clearCalls = 0;

  @override
  Stream<NowPlayingRemoteEvent> get events =>
      isSupported ? remoteEvents.stream : const Stream.empty();

  @override
  Future<void> updateMetadata(NowPlayingMetadata metadata) async {
    if (!isSupported) return;
    metadataHistory.add(metadata);
  }

  @override
  Future<void> clear() async {
    if (!isSupported) return;
    clearCalls++;
  }

  void dispose() {
    remoteEvents.close();
  }
}

class _TestAnime4kShaderManager extends Anime4kShaderManager {
  _TestAnime4kShaderManager() : super(isWindows: false);

  @override
  Future<List<String>> ensureExtracted(Anime4kPreset preset) async {
    return [
      for (final file in Anime4kShaderManager.shaderFileNamesFor(preset))
        '/fake/shaders/$file',
    ];
  }
}

class _NoopSkipCacheRepository implements SkipCacheRepository {
  const _NoopSkipCacheRepository();

  @override
  Future<MalLookupCacheEntry?> readMalId(int subjectId) async =>
      const MalLookupCacheEntry(malId: null);

  @override
  Future<void> saveMalId(int subjectId, int? malId) async {}

  @override
  Future<List<CloudSkipInterval>?> readSkipIntervals(
    int malId,
    String episodeNumber,
  ) async => const [];

  @override
  Future<void> saveSkipIntervals(
    int malId,
    String episodeNumber,
    List<CloudSkipInterval> intervals,
  ) async {}
}

class _RecordingSkipCacheRepository implements SkipCacheRepository {
  final List<String> queriedEpisodeNumbers = <String>[];
  int readMalIdCalls = 0;

  @override
  Future<MalLookupCacheEntry?> readMalId(int subjectId) async {
    readMalIdCalls++;
    return const MalLookupCacheEntry(malId: 52991);
  }

  @override
  Future<void> saveMalId(int subjectId, int? malId) async {}

  @override
  Future<List<CloudSkipInterval>?> readSkipIntervals(
    int malId,
    String episodeNumber,
  ) async {
    queriedEpisodeNumbers.add(episodeNumber);
    return const [];
  }

  @override
  Future<void> saveSkipIntervals(
    int malId,
    String episodeNumber,
    List<CloudSkipInterval> intervals,
  ) async {}
}

class _InterimTickOnOpenPlatformPlayer extends FakePlatformPlayer {
  _InterimTickOnOpenPlatformPlayer({required this.openDuration});

  final Duration openDuration;

  @override
  Future<void> open(Playable playable, {bool play = true}) async {
    await super.open(playable, play: play);
    emitDuration(openDuration);
    emitPosition(const Duration(milliseconds: 200));
  }
}

void main() {
  const subjectId = 42;
  const subjectName = '葬送的芙莉莲';
  const ep1 = MergedEpisode(
    episode: _TestEpisode('xifan', '第01集'),
    sourceId: 'xifan',
  );
  const ep2 = MergedEpisode(
    episode: _TestEpisode('xifan', '第02集'),
    sourceId: 'xifan',
  );
  const ep3 = MergedEpisode(
    episode: _TestEpisode('xifan', '第03集'),
    sourceId: 'xifan',
  );
  const allMerged = [ep1, ep2, ep3];
  const bangumiEpisodes = [
    SubjectEpisode(
      episodeId: 1001,
      sort: 1,
      ep: '1',
      name: '冒険の終わり',
      nameCn: '冒险的结束',
      airdate: '2023-09-29',
      type: 'MAIN',
    ),
    SubjectEpisode(
      episodeId: 1002,
      sort: 2,
      ep: '2',
      name: '別に魔法じゃなくたって…',
      nameCn: '并非魔法',
      airdate: '2023-09-29',
      type: 'MAIN',
    ),
    SubjectEpisode(
      episodeId: 1003,
      sort: 3,
      ep: '3',
      name: '人を殺す魔法',
      nameCn: '杀人魔法',
      airdate: '2023-09-29',
      type: 'MAIN',
    ),
  ];

  late FakePlatformPlayer fakePlatform;
  late Player player;
  late _FakeAirPlayCastChannel castChannel;
  late _FakeDlnaDiscoveryService dlnaDiscoveryService;
  late _FakeDlnaCastEngine dlnaCastEngine;
  late _FakeDesktopWindowChannel desktopWindowChannel;
  late _FakeNowPlayingChannel nowPlayingChannel;
  late _TestAnime4kShaderManager anime4kManager;
  late List<String> wakelockCalls;
  late List<int> autoMarkedIds;
  late List<BoxFit> observedVideoFits;
  late List<bool> fullscreenTransitions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakePlatform = FakePlatformPlayer();
    player = Player(platformPlayer: fakePlatform);
    castChannel = _FakeAirPlayCastChannel();
    dlnaDiscoveryService = _FakeDlnaDiscoveryService();
    dlnaCastEngine = _FakeDlnaCastEngine();
    desktopWindowChannel = _FakeDesktopWindowChannel();
    nowPlayingChannel = _FakeNowPlayingChannel();
    anime4kManager = _TestAnime4kShaderManager();
    wakelockCalls = <String>[];
    autoMarkedIds = <int>[];
    observedVideoFits = <BoxFit>[];
    fullscreenTransitions = <bool>[];
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    castChannel.dispose();
    dlnaCastEngine.dispose();
    nowPlayingChannel.dispose();
  });

  Widget buildHarness({
    MergedEpisode initialEpisode = ep1,
    List<MergedEpisode>? overrideEpisodes,
    List<MediaPlaybackSource>? overrideCandidatesForInitial,
    Map<MergedEpisode, List<MediaPlaybackSource>>? overrideCandidatesByEpisode,
    Future<Directory?> Function()? downloadsDirectoryProvider,
    SubtitleFilePicker? subtitleFilePicker,
    LanCastProxyServer? lanProxyServer,
    DlnaDiscoveryService? overrideDlnaDiscoveryService,
    DlnaCastEngine? overrideDlnaCastEngine,
    RqbitEngine? rqbitEngine,
    DownloadQueueController Function()? queueControllerFactory,
    BangumiEpisodeCollectionApi? bangumiEpisodeApi,
    DesktopWindowChannel? overrideDesktopWindowChannel,
    NowPlayingChannel? overrideNowPlayingChannel,
    SkipCacheRepository? skipCacheRepository,
    bool pushAsRoute = false,
  }) {
    final effectiveEpisodes = overrideEpisodes ?? allMerged;
    final episodesToStub = <MergedEpisode>{
      ...effectiveEpisodes,
      initialEpisode,
    };
    Widget buildPlayerWidget() => PlayerScreen(
      episode: initialEpisode,
      subjectId: subjectId,
      subjectName: subjectName,
      debugPlayer: player,
      debugVideoBuilder: (context, fit) {
        observedVideoFits.add(fit);
        return ColoredBox(
          key: const Key('debug-video-surface'),
          color: Colors.black,
          child: SizedBox.expand(child: Text(fit.name)),
        );
      },
      debugDownloadsDirectoryProvider: downloadsDirectoryProvider,
      debugSubtitleFilePicker: subtitleFilePicker,
      debugFullscreenCallback: (enter) async {
        fullscreenTransitions.add(enter);
      },
    );
    return ProviderScope(
      overrides: [
        bangumiEpisodeCollectionApiProvider.overrideWithValue(
          bangumiEpisodeApi ?? _FakeBangumiCoverApi(),
        ),
        wakelockServiceProvider.overrideWithValue(
          WakelockService(
            enableFn: () async => wakelockCalls.add('enable'),
            disableFn: () async => wakelockCalls.add('disable'),
          ),
        ),
        airPlayCastChannelProvider.overrideWithValue(castChannel),
        dlnaDiscoveryServiceProvider.overrideWithValue(
          overrideDlnaDiscoveryService ?? dlnaDiscoveryService,
        ),
        dlnaCastEngineProvider.overrideWithValue(
          overrideDlnaCastEngine ?? dlnaCastEngine,
        ),
        desktopWindowChannelProvider.overrideWithValue(
          overrideDesktopWindowChannel ?? desktopWindowChannel,
        ),
        nowPlayingChannelProvider.overrideWithValue(
          overrideNowPlayingChannel ?? nowPlayingChannel,
        ),
        anime4kShaderManagerProvider.overrideWithValue(anime4kManager),
        skipCacheRepositoryProvider.overrideWithValue(
          skipCacheRepository ?? const _NoopSkipCacheRepository(),
        ),
        lanCastProxyServerProvider.overrideWithValue(
          lanProxyServer ?? _FakeLanCastProxyServer(),
        ),
        if (rqbitEngine != null)
          rqbitEngineProvider.overrideWithValue(rqbitEngine),
        mediaSourcesProvider.overrideWithValue(const [
          _TestMediaSource('xifan', '稀饭动漫'),
        ]),
        subjectEpisodesControllerProvider(
          subjectId: subjectId,
          subjectName: subjectName,
        ).overrideWith(() => _StubSubjectEpisodesController(effectiveEpisodes)),
        subjectMainEpisodesControllerProvider(
          subjectId: subjectId,
        ).overrideWith(() => _StubMainEpisodesController(bangumiEpisodes)),
        subjectEpisodeProgressControllerProvider(
          subjectId,
        ).overrideWith(() => _RecordingProgressController(autoMarkedIds)),
        downloadQueueControllerProvider.overrideWith(
          queueControllerFactory ?? _StubQueueController.new,
        ),
        for (final ep in episodesToStub) ...[
          episodePlayControllerProvider(
            episode: ep,
            subjectId: subjectId,
          ).overrideWith(
            () => _StubEpisodePlayController(
              overrideCandidatesByEpisode?[ep] ??
                  (ep == initialEpisode && overrideCandidatesForInitial != null
                      ? overrideCandidatesForInitial
                      : [
                          _TestPlaybackSource(
                            'https://cdn.example.com/${ep.title}.mp4',
                          ),
                        ]),
            ),
          ),
          downloadedEpisodeForEpisodeProvider(
            subjectId,
            ep.title,
          ).overrideWith((ref) async => false),
        ],
      ],
      child: MaterialApp(
        home: pushAsRoute
            ? Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    key: const Key('open-player-route'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => buildPlayerWidget(),
                        ),
                      );
                    },
                    child: const Text('Open'),
                  ),
                ),
              )
            : buildPlayerWidget(),
      ),
    );
  }

  testWidgets(
    'wakelock stays enabled during playback and AirPlay casting, disables when paused or disposed',
    (tester) async {
      await tester.pumpWidget(buildHarness());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // `open()` starts playing -> wakelock enabled.
      expect(wakelockCalls.last, 'enable');

      // Start AirPlay casting -> local player pauses, but wakelock MUST stay enabled!
      wakelockCalls.clear();
      castChannel.controller.add(
        const CastEvent(
          type: CastEventType.activated,
          deviceName: 'Living Room TV',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(fakePlatform.state.playing, isFalse);
      expect(wakelockCalls, contains('enable'));
      expect(wakelockCalls.last, 'enable');

      // Stop casting -> resumes local playback -> still enabled.
      castChannel.controller.add(
        const CastEvent(type: CastEventType.deactivated, lastPositionMs: 1000),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      // Pause while NOT casting -> wakelock disabled.
      wakelockCalls.clear();
      await player.pause();
      await tester.pump();
      expect(wakelockCalls.last, 'disable');

      // Resume -> wakelock enabled, then dispose -> wakelock disabled!
      await player.play();
      await tester.pump();
      wakelockCalls.clear();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(wakelockCalls, contains('disable'));
    },
  );

  testWidgets(
    'cancels error stream subscription on dispose without leaking listeners',
    (tester) async {
      await tester.pumpWidget(buildHarness());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(fakePlatform.hasErrorListener, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(fakePlatform.hasErrorListener, isFalse);
    },
  );

  testWidgets(
    'reads defaultSpeed and autoPlayNext from PlaybackPreferencesStorage',
    (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final playbackPrefs = PlaybackPreferencesStorage(prefs);
      await playbackPrefs.setDefaultSpeed(1.5);
      await playbackPrefs.setAutoPlayNext(false);

      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fakePlatform.state.rate, 1.5);

      // Emit completed: with autoPlayNext == false, should stay on 第01集!
      fakePlatform.emitCompleted(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('第01集'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'syncs WatchHistoryStorage and LastPlayedEpisodeStorage across open, 5s tick, auto-next, and drawer selection (preserving initialSourceId)',
    (tester) async {
      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final prefs = await SharedPreferences.getInstance();
      final watchHistory = WatchHistoryStorage(prefs);
      final lastPlayed = LastPlayedEpisodeStorage(prefs);

      // Initial open recorded ep1 -> bangumiEpisodeId 1001.
      expect(lastPlayed.get(subjectId), 1001);
      var entries = await watchHistory.getAll();
      expect(entries.single.episodeTitle, '第01集');
      expect(entries.single.bangumiEpisodeId, 1001);

      // Advance position + duration and trigger 5s periodic save timer.
      fakePlatform.emitDuration(const Duration(minutes: 24));
      fakePlatform.emitPosition(const Duration(minutes: 5));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 20));
      entries = await watchHistory.getAll();
      expect(
        entries.single.positionMs,
        const Duration(minutes: 5).inMilliseconds,
      );
      expect(
        entries.single.durationMs,
        const Duration(minutes: 24).inMilliseconds,
      );

      // Auto-advance on completed -> ep2 (bangumiEpisodeId 1002).
      fakePlatform.emitCompleted(true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(lastPlayed.get(subjectId), 1002);
      entries = await watchHistory.getAll();
      expect(entries.single.episodeTitle, '第02集');
      expect(entries.single.bangumiEpisodeId, 1002);

      // Open drawer -> verify EpisodeSourceGrid receives initialSourceId == 'xifan' -> pick 第03集.
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final grid = tester.widget<EpisodeSourceGrid>(
        find.byType(EpisodeSourceGrid),
      );
      expect(grid.initialSourceId, 'xifan');

      await tester.tap(find.text('第03集'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(lastPlayed.get(subjectId), 1003);
      entries = await watchHistory.getAll();
      expect(entries.single.episodeTitle, '第03集');
      expect(entries.single.bangumiEpisodeId, 1003);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'triggers markWatchedAuto once when reaching 85% of >=60s video and autoMarkWatched is enabled',
    (tester) async {
      await tester.pumpWidget(buildHarness(initialEpisode: ep2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Short duration (< 60s) must NOT trigger auto-mark even past 85%.
      fakePlatform.emitDuration(const Duration(seconds: 30));
      fakePlatform.emitPosition(const Duration(seconds: 28));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(autoMarkedIds, isEmpty);

      // Real episode duration (20 min = 1200s): 84% (1008s) -> still not marked.
      fakePlatform.emitDuration(const Duration(minutes: 20));
      fakePlatform.emitPosition(const Duration(seconds: 1008));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(autoMarkedIds, isEmpty);

      // 85% (1020s) -> triggers markWatchedAuto(1002) ONCE!
      fakePlatform.emitPosition(const Duration(seconds: 1020));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(autoMarkedIds, [1002]);

      // Subsequent ticks (90%, 95%) must NOT duplicate the call!
      fakePlatform.emitPosition(const Duration(seconds: 1100));
      fakePlatform.emitPosition(const Duration(seconds: 1150));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(autoMarkedIds, [1002]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'keyboard shortcuts [, ], S (chapter & +85s), M (mute), aspect fit cycle, and TrackSwitchSheet work',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness(initialEpisode: ep2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // `[` -> previous episode (ep1), `]` -> next episode (ep2).
      await tester.sendKeyEvent(LogicalKeyboardKey.bracketLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('第01集'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('第02集'), findsOneWidget);

      // `S` without chapters -> seeks +85s.
      fakePlatform.emitDuration(const Duration(minutes: 24));
      fakePlatform.emitPosition(const Duration(seconds: 10));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pump();
      expect(fakePlatform.seeks.last, const Duration(seconds: 95));

      // `S` with mpv chapter-list containing OP -> jumps directly to chapter end (90s).
      fakePlatform.emitPosition(const Duration(seconds: 5));
      fakePlatform.properties['chapter-list'] = jsonEncode([
        {'title': 'OP', 'time': 0.0},
        {'title': 'Main Part', 'time': 90.0},
      ]);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pump();
      expect(fakePlatform.seeks.last, const Duration(seconds: 90));

      // `M` toggles mute (0) and unmute (100).
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(fakePlatform.state.volume, 0.0);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(fakePlatform.state.volume, 100.0);

      // Aspect ratio cycles contain -> cover -> fill -> contain via More menu.
      Future<void> tapVideoFitInMoreMenu() async {
        await tester.tap(find.byKey(const Key('player-more-menu-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        await tester.tap(find.byKey(const Key('more-action-video-fit')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
      }

      await tapVideoFitInMoreMenu();
      expect(observedVideoFits.last, BoxFit.cover);
      await tapVideoFitInMoreMenu();
      expect(observedVideoFits.last, BoxFit.fill);
      await tapVideoFitInMoreMenu();
      expect(observedVideoFits.last, BoxFit.contain);

      // Subtitle/Audio pill opens TrackSwitchSheet.
      await tester.tap(find.byKey(const Key('track-pill-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(TrackSwitchSheet), findsOneWidget);

      Navigator.of(tester.element(find.byType(TrackSwitchSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'desktop MouseRegion auto-hides controls and cursor after 3s, and wakes on hover',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(buildHarness());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      MouseRegion mouseRegion() => tester.widget<MouseRegion>(
        find.byKey(const Key('player-mouse-region')),
      );

      expect(mouseRegion().cursor, SystemMouseCursors.basic);
      expect(find.byKey(const Key('player-more-menu-button')), findsOneWidget);

      // Let 3 seconds elapse -> controls hide & cursor becomes none!
      await tester.pump(const Duration(seconds: 3));
      expect(mouseRegion().cursor, SystemMouseCursors.none);
      expect(find.byKey(const Key('player-more-menu-button')), findsNothing);

      // Move mouse -> controls wake up & cursor becomes basic!
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: const Offset(200, 200));
      addTearDown(gesture.removePointer);
      await gesture.moveTo(const Offset(400, 300));
      await tester.pump();

      expect(mouseRegion().cursor, SystemMouseCursors.basic);
      expect(find.byKey(const Key('player-more-menu-button')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'gestures: mobile left/center/right double-tap, desktop double-tap fullscreen, horizontal drag seek preview, and long-press / hold-right-arrow 3.0x fast-forward',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Start on mobile (Android default in flutter_test).
      await tester.pumpWidget(buildHarness());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      fakePlatform.emitDuration(const Duration(minutes: 20));
      fakePlatform.emitPosition(const Duration(seconds: 60));

      Future<void> doubleTapAt(Offset point) async {
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 50));
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Left zone double-tap -> -10s (50s).
      await doubleTapAt(const Offset(100, 300));
      expect(fakePlatform.seeks.last, const Duration(seconds: 50));

      // Right zone double-tap -> +10s (60s).
      await doubleTapAt(const Offset(800, 300));
      expect(fakePlatform.seeks.last, const Duration(seconds: 60));

      // Center zone double-tap -> toggles play/pause (was playing -> paused).
      expect(fakePlatform.state.playing, isTrue);
      await doubleTapAt(const Offset(450, 300));
      expect(fakePlatform.state.playing, isFalse);

      // Horizontal drag shows seek preview HUD and seeks on release.
      final drag = await tester.startGesture(const Offset(200, 300));
      await drag.moveBy(const Offset(50, 0));
      await tester.pump();
      await drag.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(find.byKey(const Key('seek-preview-hud')), findsOneWidget);
      await drag.up();
      await tester.pump();
      expect(find.byKey(const Key('seek-preview-hud')), findsNothing);
      expect(fakePlatform.seeks.last.inSeconds, greaterThan(60));

      // Long-press on video surface -> 3.0x fast-forward HUD -> release restores 1.0x!
      final press = await tester.startGesture(const Offset(450, 300));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(find.text('3.0x 快进中 ⏩'), findsOneWidget);
      expect(fakePlatform.state.rate, 3.0);
      await press.up();
      await tester.pump();
      expect(find.text('3.0x 快进中 ⏩'), findsNothing);
      expect(fakePlatform.state.rate, 1.0);

      // Holding Right Arrow key -> 3.0x fast-forward HUD -> key up restores 1.0x!
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('3.0x 快进中 ⏩'), findsOneWidget);
      expect(fakePlatform.state.rate, 3.0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.text('3.0x 快进中 ⏩'), findsNothing);
      expect(fakePlatform.state.rate, 1.0);

      // Desktop double-tap toggles fullscreen!
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await doubleTapAt(const Offset(450, 300));
      expect(fullscreenTransitions, [true]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'desktop screenshot saves PNG file to downloads directory and displays path SnackBar',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final tempDir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('animeow_shot_'),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        });
      });
      fakePlatform.screenshotBytes = Uint8List.fromList([
        137,
        80,
        78,
        71,
        1,
        2,
        3,
      ]);

      await tester.pumpWidget(
        buildHarness(downloadsDirectoryProvider: () async => tempDir),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('player-more-menu-button')));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('more-action-screenshot')));
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('暂未支持保存截图'), findsNothing);
      expect(find.textContaining('AniMeow_Screenshot_'), findsOneWidget);

      final savedBytes = await tester.runAsync(() async {
        final files = await tempDir.list().toList();
        expect(files, hasLength(1));
        final savedFile = files.single as File;
        expect(savedFile.path, contains('AniMeow_Screenshot_'));
        expect(savedFile.path, endsWith('.png'));
        return savedFile.readAsBytes();
      });
      expect(savedBytes, [137, 80, 78, 71, 1, 2, 3]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'PlayerScreen renders without RenderFlex overflow on narrow (480x800) and wide (1280x800) surfaces',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final size in [const Size(480, 800), const Size(1280, 800)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(buildHarness(initialEpisode: ep2));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'pre-stages castable network candidate past LocalFilePlaybackSource, keeps top bar visible during picker/casting, and updates CastPlaceholder progress',
    (tester) async {
      await tester.pumpWidget(
        buildHarness(
          initialEpisode: ep1,
          overrideCandidatesForInitial: const [
            LocalFilePlaybackSource('/tmp/ep1.mp4'),
            XifanPlaybackSource(url: 'https://cdn.example.com/ep1.m3u8'),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Local player opens local file, while AirPlay pre-stages the castable network candidate!
      expect(castChannel.preparedUrls, ['https://cdn.example.com/ep1.m3u8']);
      expect(find.text('投屏'), findsOneWidget);

      // Opening the native AirPlay picker prevents the 3s auto-hide timer from hiding PlayerTopBar.
      castChannel.controller.add(
        const CastEvent(type: CastEventType.pickerOpened),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      // Selecting an AirPlay device activates casting with the network URL (not /tmp/ep1.mp4)
      // and keeps PlayerTopBar visible past 3s with active device capsule.
      castChannel.controller.add(
        const CastEvent(type: CastEventType.pickerClosed),
      );
      castChannel.controller.add(
        const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(castChannel.startedUrls, ['https://cdn.example.com/ep1.m3u8']);
      expect(find.text('正在投屏到 客厅电视'), findsOneWidget);
      expect(find.text('投屏中 · 客厅电视'), findsOneWidget);

      await tester.pump(const Duration(seconds: 4));
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      // Native progress event updates CastPlaceholder time label and play/pause icon.
      castChannel.controller.add(
        const CastEvent(
          type: CastEventType.progress,
          positionMs: 125000,
          durationMs: 1450000,
          isPlaying: false,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(find.text('02:05 / 24:10'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'shows unsupported-cast capsule and SnackBar with quick source-drawer action across macOS, Android, and Windows',
    (tester) async {
      for (final targetPlatform in const [
        TargetPlatform.macOS,
        TargetPlatform.android,
        TargetPlatform.windows,
      ]) {
        debugDefaultTargetPlatformOverride = targetPlatform;
        fakePlatform = FakePlatformPlayer();
        player = Player(platformPlayer: fakePlatform);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final unsupportedBtn = find.byKey(const Key('unsupported-cast-button'));
        expect(unsupportedBtn, findsOneWidget);
        expect(find.text('不可投屏'), findsOneWidget);

        await tester.tap(unsupportedBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.textContaining('不支持直接投屏'), findsOneWidget);
        expect(find.text('切换片源'), findsOneWidget);

        await tester.tap(find.text('切换片源'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('选集'), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'wraps offline-only LocalFilePlaybackSource via LanCastProxyServer for AirPlay and degrades cleanly when LAN IP unavailable',
    (tester) async {
      final lanProxy = _FakeLanCastProxyServer();
      await tester.pumpWidget(
        buildHarness(
          initialEpisode: ep1,
          overrideCandidatesForInitial: const [
            LocalFilePlaybackSource('/tmp/offline_ep1.mp4'),
          ],
          lanProxyServer: lanProxy,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(lanProxy.registeredSources, hasLength(1));
      expect(castChannel.preparedUrls, [
        'http://192.168.1.50:54321/cast/token-1/stream',
      ]);

      castChannel.controller.add(
        const CastEvent(type: CastEventType.activated, deviceName: '书房电视'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(castChannel.startedUrls, [
        'http://192.168.1.50:54321/cast/token-1/stream',
      ]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      // When LAN IP is unavailable (baseUrl: null), degrades cleanly to unsupported-cast capsule!
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final offlineLanProxy = _FakeLanCastProxyServer(baseUrl: null);
      await tester.pumpWidget(
        buildHarness(
          initialEpisode: ep1,
          overrideCandidatesForInitial: const [
            LocalFilePlaybackSource('/tmp/offline_ep1.mp4'),
          ],
          lanProxyServer: offlineLanProxy,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('unsupported-cast-button')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets(
    'displays live BT speed/peers/progress telemetry while buffering and exempts active BT swarm from 30s buffer fallback',
    (tester) async {
      final btSource = _FakeTorrentPlaybackSource(
        streamUrl: 'http://127.0.0.1:3030/torrents/7/stream/0',
        torrentId: 7,
      );
      const fallbackHttp = XifanPlaybackSource(
        url: 'https://cdn.example.com/fallback.m3u8',
      );
      final fakeEngine = _FakeRqbitEngine({
        7: const TorrentLiveStats(
          state: 'live',
          progressFraction: 0.145,
          downloadSpeedBytesPerSec: 2621440,
          speedHumanReadable: '2.5 MiB/s',
          livePeers: 8,
          connectingPeers: 2,
          finished: false,
        ),
      });

      await tester.pumpWidget(
        buildHarness(
          initialEpisode: ep1,
          overrideCandidatesForInitial: [btSource, fallbackHttp],
          rqbitEngine: fakeEngine,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      fakePlatform.emitBuffering(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byKey(const Key('bt-buffering-telemetry')), findsOneWidget);
      expect(find.textContaining('2.5 MiB/s'), findsOneWidget);
      expect(find.textContaining('节点 8'), findsOneWidget);
      expect(find.textContaining('14.5%'), findsOneWidget);

      // Even after 35s of buffering, active BT download must NOT fall back to candidate 2!
      await tester.pump(const Duration(seconds: 35));
      expect(
        (fakePlatform.lastOpened! as Media).uri,
        'http://127.0.0.1:3030/torrents/7/stream/0',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'tapping download action when paused resumes the download via DownloadQueueController',
    (tester) async {
      final resumedKeys = <String>[];
      final key = '$subjectId::${ep1.sourceId}::${ep1.title}';
      await tester.pumpWidget(
        buildHarness(
          initialEpisode: ep1,
          queueControllerFactory: () => _PausedQueueController({
            key: const DownloadQueueItem(
              status: DownloadQueueStatus.paused,
              received: 42,
              total: 100,
            ),
          }, resumedKeys),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('more-action-download')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(resumedKeys, [key]);
      expect(find.text('已恢复离线缓存'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'PopScope intercepts back gesture to exit fullscreen first instead of popping PlayerScreen',
    (tester) async {
      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('fullscreen-button')));
      await tester.pump();
      expect(fullscreenTransitions, [true]);

      final didPop = await tester.binding.handlePopRoute();
      await tester.pump();
      expect(didPop, isTrue);
      expect(fullscreenTransitions, [true, false]);
      expect(find.byType(PlayerScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'resolves and persists subject cover imageUrl into WatchHistoryStorage on first playback',
    (tester) async {
      await tester.pumpWidget(
        buildHarness(
          initialEpisode: ep1,
          bangumiEpisodeApi: _FakeBangumiCoverApi(const {
            subjectId: 'https://lain.bgm.tv/pic/cover/c/frieren.jpg',
          }),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final prefs = await SharedPreferences.getInstance();
      final history = await WatchHistoryStorage(prefs).getAll();
      expect(history, hasLength(1));
      expect(
        history.single.imageUrl,
        'https://lain.bgm.tv/pic/cover/c/frieren.jpg',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'mini-player button and P shortcut enter floating mini-player, hide standard chrome, restore via overlay/Escape, and exitMiniPlayer on dispose',
    (tester) async {
      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Enter fullscreen first to verify mini-player exits fullscreen cleanly.
      await tester.tap(find.byKey(const Key('fullscreen-button')));
      await tester.pump();
      expect(fullscreenTransitions, [true]);

      // Tap mini-player button -> exits fullscreen first, then enters mini-player.
      await tester.tap(find.byKey(const Key('mini-player-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fullscreenTransitions, [true, false]);
      expect(desktopWindowChannel.enterCalls, 1);
      expect(desktopWindowChannel.mini, isTrue);
      expect(find.byType(MiniPlayerOverlay), findsOneWidget);
      expect(find.byType(PlayerTopBar), findsNothing);
      expect(find.byType(PlayerBottomBar), findsNothing);
      expect(castChannel.buttonVisibilityCalls.last, isFalse);

      // Reveal MiniPlayerOverlay controls via tap, then restore via restore button.
      await tester.tap(find.byKey(const Key('mini-player-overlay')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('mini-player-restore-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(desktopWindowChannel.exitCalls, 1);
      expect(desktopWindowChannel.mini, isFalse);
      expect(find.byType(MiniPlayerOverlay), findsNothing);
      expect(find.byType(PlayerBottomBar), findsOneWidget);

      // Press P shortcut -> enters mini-player again.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(desktopWindowChannel.enterCalls, 2);
      expect(find.byType(MiniPlayerOverlay), findsOneWidget);

      // Dragging MiniPlayerOverlay triggers startWindowDrag().
      await tester.drag(
        find.byKey(const Key('mini-player-overlay')),
        const Offset(30, 20),
      );
      await tester.pump();
      expect(desktopWindowChannel.dragCalls, greaterThanOrEqualTo(1));

      // Escape exits mini-player back to normal window.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(desktopWindowChannel.exitCalls, 2);
      expect(find.byType(MiniPlayerOverlay), findsNothing);

      // Re-enter mini-player; system back gesture exits mini-player first without popping.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(desktopWindowChannel.mini, isTrue);
      final didInterceptPop = await tester.binding.handlePopRoute();
      await tester.pump();
      expect(didInterceptPop, isTrue);
      expect(desktopWindowChannel.mini, isFalse);
      expect(find.byType(PlayerScreen), findsOneWidget);

      // Re-enter mini-player, then dispose PlayerScreen -> ALWAYS calls exitMiniPlayer().
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(desktopWindowChannel.mini, isTrue);
      final exitsBeforeDispose = desktopWindowChannel.exitCalls;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(desktopWindowChannel.exitCalls, greaterThan(exitsBeforeDispose));

      // Pushing PlayerScreen onto a Navigator and tapping mini-player-close-button
      // exits mini-player and pops the PlayerScreen route cleanly.
      fakePlatform = FakePlatformPlayer();
      player = Player(platformPlayer: fakePlatform);
      await tester.pumpWidget(
        buildHarness(initialEpisode: ep1, pushAsRoute: true),
      );
      await tester.tap(find.byKey(const Key('open-player-route')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(PlayerScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('mini-player-button')));
      await tester.pump();
      expect(desktopWindowChannel.mini, isTrue);

      await tester.tap(find.byKey(const Key('mini-player-overlay')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byKey(const Key('mini-player-close-button')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 100));

      expect(desktopWindowChannel.mini, isFalse);
      expect(find.byType(PlayerScreen), findsNothing);
    },
  );

  testWidgets(
    'NowPlayingChannel receives metadata updates, handles remote media key commands, and clears on dispose',
    (tester) async {
      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      fakePlatform.emitDuration(const Duration(minutes: 24));
      await tester.pump();

      expect(nowPlayingChannel.metadataHistory, isNotEmpty);
      final initialMeta = nowPlayingChannel.metadataHistory.last;
      expect(initialMeta.title, '第01集');
      expect(initialMeta.artist, subjectName);
      expect(
        initialMeta.durationMs,
        const Duration(minutes: 24).inMilliseconds,
      );
      expect(initialMeta.isPlaying, isTrue);
      expect(initialMeta.canNext, isTrue);
      expect(initialMeta.canPrevious, isFalse);

      // Rapid position ticks within <2s are throttled; >=2s pushes an update.
      final countBeforeTicks = nowPlayingChannel.metadataHistory.length;
      fakePlatform.emitPosition(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect(nowPlayingChannel.metadataHistory.length, countBeforeTicks);

      await tester.pump(const Duration(seconds: 2));
      fakePlatform.emitPosition(const Duration(seconds: 3));
      await tester.pump();
      expect(
        nowPlayingChannel.metadataHistory.length,
        greaterThan(countBeforeTicks),
      );
      expect(nowPlayingChannel.metadataHistory.last.positionMs, 3000);

      // Remote togglePlayPause -> pauses, then resumes.
      expect(fakePlatform.state.playing, isTrue);
      nowPlayingChannel.remoteEvents.add(
        const NowPlayingRemoteEvent(
          type: NowPlayingRemoteActionType.togglePlayPause,
        ),
      );
      await tester.pump();
      expect(fakePlatform.state.playing, isFalse);

      nowPlayingChannel.remoteEvents.add(
        const NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.play),
      );
      await tester.pump();
      expect(fakePlatform.state.playing, isTrue);

      // Remote seek -> seeks player to target positionMs.
      nowPlayingChannel.remoteEvents.add(
        const NowPlayingRemoteEvent(
          type: NowPlayingRemoteActionType.seek,
          positionMs: 42000,
        ),
      );
      await tester.pump();
      expect(fakePlatform.seeks, contains(const Duration(seconds: 42)));

      // Remote nextTrack -> advances to ep2 and updates NowPlayingMetadata.
      nowPlayingChannel.remoteEvents.add(
        const NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.nextTrack),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        Uri.decodeFull((fakePlatform.lastOpened! as Media).uri),
        'https://cdn.example.com/第02集.mp4',
      );
      expect(nowPlayingChannel.metadataHistory.last.title, '第02集');
      expect(nowPlayingChannel.metadataHistory.last.canPrevious, isTrue);

      // Dispose -> clears NowPlayingInfoCenter.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(nowPlayingChannel.clearCalls, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'applies subtitle style and Anime4K shaders to mpv properties live and persists to PlaybackPreferencesStorage',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final setupPrefs = PlaybackPreferencesStorage(
        await SharedPreferences.getInstance(),
      );
      await setupPrefs.setAnime4kPreset(Anime4kPreset.lite);
      await setupPrefs.setSubtitleStyle(
        const SubtitleStylePreferences(
          fontSize: 54,
          colorArgb: SubtitleStylePreferences.warmYellowArgb,
        ),
      );

      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Startup applies saved subtitle style & Anime4K shaders to mpv.
      expect(fakePlatform.properties['sub-font-size'], '54');
      expect(fakePlatform.properties['sub-color'], '#FFFFE066');
      expect(
        fakePlatform.properties['glsl-shaders'],
        contains('Anime4K_Restore_CNN_S.glsl'),
      );

      // Open TrackSwitchSheet and change subtitle color to softCyan + Anime4K to hq.
      await tester.tap(find.byKey(const Key('track-pill-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final cyanChip = find.byKey(const Key('subtitle-color-0xFF80E5FF'));
      await tester.ensureVisible(cyanChip);
      await tester.pump();
      await tester.tap(cyanChip);
      await tester.pump();
      expect(fakePlatform.properties['sub-color'], '#FF80E5FF');

      final hqSegment = find.descendant(
        of: find.byKey(const Key('player-anime4k-selector')),
        matching: find.text('高画质'),
      );
      await tester.ensureVisible(hqSegment);
      await tester.pump();
      await tester.tap(hqSegment);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        fakePlatform.properties['glsl-shaders'],
        contains('Anime4K_Upscale_CNN_x2_VL.glsl'),
      );

      // Close TrackSwitchSheet, then switch Anime4K via More menu -> more-action-anime4k.
      Navigator.of(tester.element(find.byType(TrackSwitchSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('more-action-anime4k')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byKey(const Key('anime4k-sheet-option-balanced')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        fakePlatform.properties['glsl-shaders'],
        contains('Anime4K_Upscale_CNN_x2_M.glsl'),
      );
      expect(find.textContaining('Anime4K 超分：均衡（推荐）'), findsOneWidget);

      final prefs = PlaybackPreferencesStorage(
        await SharedPreferences.getInstance(),
      );
      expect(prefs.getAnime4kPreset(), Anime4kPreset.balanced);
      expect(
        prefs.getSubtitleStyle().colorArgb,
        SubtitleStylePreferences.softCyanArgb,
      );

      // Switching to next episode re-applies mpv properties after opening new media.
      fakePlatform.properties.clear();
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(fakePlatform.properties['sub-color'], '#FF80E5FF');
      expect(
        fakePlatform.properties['glsl-shaders'],
        contains('Anime4K_Upscale_CNN_x2_M.glsl'),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  group('Auto OP/ED detection and skipping', () {
    testWidgets(
      'displays floating skip pill on entering mpv OP chapter and seeks to OP end on tap',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': false,
          'playback_pref_auto_skip_ed': false,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Part A', 'time': 120.0},
        ]);

        await tester.pumpWidget(buildHarness());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // During Avant (10s), floating OP pill is NOT shown.
        fakePlatform.emitPosition(const Duration(seconds: 10));
        await tester.pump();
        expect(find.byKey(const Key('skip-segment-pill')), findsNothing);

        // Entering OP (31s) reveals floating '跳过片头' pill.
        fakePlatform.emitPosition(const Duration(seconds: 31));
        await tester.pump();
        expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);
        expect(find.text('跳过片头'), findsWidgets);

        fakePlatform.seeks.clear();
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('skip-segment-pill')),
            matching: find.text('跳过片头'),
          ),
        );
        await tester.pump();

        expect(fakePlatform.seeks, contains(const Duration(seconds: 120)));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'auto-skips OP when autoSkipOp is enabled and supports 5s undo without re-skipping',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': false,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Part A', 'time': 120.0},
        ]);

        await tester.pumpWidget(buildHarness());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        fakePlatform.emitPosition(const Duration(seconds: 29));
        await tester.pump();

        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(seconds: 31));
        await tester.pump();

        expect(fakePlatform.seeks, [const Duration(seconds: 120)]);
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);

        // Tapping undo seeks back to 31s and suppresses re-skipping on subsequent OP ticks.
        fakePlatform.seeks.clear();
        await tester.tap(find.byKey(const Key('skip-undo-button')));
        await tester.pump();
        expect(fakePlatform.seeks, [const Duration(seconds: 31)]);

        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(seconds: 32));
        await tester.pump();
        expect(fakePlatform.seeks, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'preserves C-Part story chapter after ED instead of jumping past episode',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': false,
          'playback_pref_auto_skip_ed': false,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Main', 'time': 0.0},
          {'title': 'ED', 'time': 1260.0},
          {'title': 'C-Part', 'time': 1350.0},
        ]);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        fakePlatform.emitPosition(const Duration(seconds: 1265));
        await tester.pump();

        expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);
        expect(find.text('跳过片尾'), findsOneWidget);

        fakePlatform.seeks.clear();
        await tester.tap(find.text('跳过片尾'));
        await tester.pump();
        expect(fakePlatform.seeks, [const Duration(seconds: 1350)]);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'keyboard S executes active ED next-episode action, resets on episode switch, and routes casting skip seeks to AirPlayCastChannel',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': false,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'OP', 'time': 30.0},
          {'title': 'Main', 'time': 120.0},
          {'title': 'ED', 'time': 1330.0},
        ]);

        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideCandidatesForInitial: const [
              XifanPlaybackSource(url: 'https://cdn.example.com/ep1.m3u8'),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // Activate AirPlay casting: autoSkipOp must NOT auto-skip while casting,
        // and tapping the floating OP pill must seek via AirPlayCastChannel.
        castChannel.controller.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        fakePlatform.seeks.clear();
        castChannel.seekCallsMs.clear();
        castChannel.controller.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 31000,
            durationMs: 1420000,
            isPlaying: true,
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(fakePlatform.seeks, isEmpty);
        expect(castChannel.seekCallsMs, isEmpty);
        expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('skip-segment-pill')),
            matching: find.text('跳过片头'),
          ),
        );
        await tester.pump();
        expect(castChannel.seekCallsMs, [120000]);
        expect(fakePlatform.seeks, isEmpty);

        // Exit casting and enter ED without C-Part -> shows '跳过片尾 · 下一集';
        // pressing keyboard S advances to 第02集 and clears the prompt.
        castChannel.controller.add(
          const CastEvent(
            type: CastEventType.deactivated,
            lastPositionMs: 1335000,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        fakePlatform.emitPosition(const Duration(seconds: 1336));
        await tester.pump();
        expect(find.text('跳过片尾 · 下一集'), findsOneWidget);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.textContaining('第02集'), findsOneWidget);
        expect(find.byKey(const Key('skip-segment-pill')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'suppresses auto-skip when mini-player mode is active even with autoSkipOp enabled',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': true,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Part A', 'time': 120.0},
        ]);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // Enter mini-player mode.
        await tester.tap(find.byKey(const Key('mini-player-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(desktopWindowChannel.mini, isTrue);
        expect(find.byType(MiniPlayerOverlay), findsOneWidget);

        // Natural entry into OP must NOT auto-skip while in mini-player mode.
        fakePlatform.emitPosition(const Duration(seconds: 29));
        await tester.pump();
        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(seconds: 31));
        await tester.pump();

        expect(fakePlatform.seeks, isEmpty);
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);
        expect(find.byKey(const Key('skip-segment-pill')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'autoSkipEd next-episode jump keeps undo pill across Episode 2 ticks and undo restores Episode 1 at originPosition without re-skipping',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': false,
          'playback_pref_auto_skip_ed': true,
          'playback_pref_auto_play_next': true,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Main', 'time': 0.0},
          {'title': 'ED', 'time': 1330.0},
        ]);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // Natural entry into ED (1329s -> 1332s) auto-advances to Episode 2.
        fakePlatform.emitPosition(const Duration(seconds: 1329));
        await tester.pump();
        fakePlatform.emitPosition(const Duration(seconds: 1332));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.textContaining('第02集'), findsOneWidget);
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);
        expect(find.text('已自动跳过片尾'), findsOneWidget);

        // Episode 2's initial 0:00 and 0:01 position ticks must NOT clear the undo pill.
        fakePlatform.emitPosition(Duration.zero);
        await tester.pump();
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);

        fakePlatform.emitPosition(const Duration(seconds: 1));
        await tester.pump();
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);

        // Tapping undo switches back to Episode 1, seeks to 1332s, and suppresses ED re-skip.
        fakePlatform.seeks.clear();
        await tester.tap(find.byKey(const Key('skip-undo-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.textContaining('第01集'), findsOneWidget);
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);
        expect(fakePlatform.seeks, contains(const Duration(seconds: 1332)));

        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(seconds: 1333));
        await tester.pump();
        fakePlatform.emitPosition(const Duration(seconds: 1335));
        await tester.pump();
        expect(fakePlatform.seeks, isEmpty);
        expect(find.textContaining('第01集'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'wires PlayerBottomBar skipSegments + dynamic skipIntroLabel, and resolves OVA title to episodeNumber null while decimal recap resolves 12.5',
      (tester) async {
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 35.0},
          {'title': 'Part A', 'time': 120.0},
          {'title': 'ED', 'time': 1260.0},
          {'title': 'C-Part', 'time': 1350.0},
        ]);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Before chapters/OP resolve, skipSegments is empty and label is '跳过片头 +85s'.
        var bottomBar = tester.widget<PlayerBottomBar>(
          find.byType(PlayerBottomBar),
        );
        expect(bottomBar.skipSegments, isEmpty);
        expect(bottomBar.skipIntroLabel, '跳过片头 +85s');

        // Emit duration so chapters resolve: OP [35s..120s] (85s span) & ED [1260s..1350s].
        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // Before OP end (50s < 120s): label is '跳过片头' and skipSegments has OP + ED.
        fakePlatform.emitPosition(const Duration(seconds: 50));
        await tester.pump();
        bottomBar = tester.widget<PlayerBottomBar>(
          find.byType(PlayerBottomBar),
        );
        expect(bottomBar.skipSegments, hasLength(2));
        expect(bottomBar.skipSegments.first.kind, SkipSegmentKind.opening);
        expect(bottomBar.skipSegments.last.kind, SkipSegmentKind.ending);
        expect(bottomBar.skipIntroLabel, '跳过片头');

        // After OP end (125s >= 120s): label reverts to '跳过片头 +85s'.
        fakePlatform.emitPosition(const Duration(seconds: 125));
        await tester.pump();
        bottomBar = tester.widget<PlayerBottomBar>(
          find.byType(PlayerBottomBar),
        );
        expect(bottomBar.skipIntroLabel, '跳过片头 +85s');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // OVA episode at index 0 of source list must resolve episodeNumber: null (never '1').
        const ovaEp = MergedEpisode(
          sourceId: 'xifan',
          episode: _TestEpisode('xifan', 'OVA 特别篇'),
        );
        final ovaSkipCache = _RecordingSkipCacheRepository();
        fakePlatform = FakePlatformPlayer();
        player = Player(platformPlayer: fakePlatform);

        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ovaEp,
            overrideEpisodes: const [ovaEp, ep1, ep2],
            skipCacheRepository: ovaSkipCache,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        final ovaContainer = ProviderScope.containerOf(
          tester.element(find.byType(PlayerScreen)),
        );
        expect(
          ovaContainer.exists(
            episodeSkipControllerProvider(
              subjectId: subjectId,
              episodeNumber: null,
            ),
          ),
          isTrue,
        );
        expect(
          ovaContainer.exists(
            episodeSkipControllerProvider(
              subjectId: subjectId,
              episodeNumber: '1',
            ),
          ),
          isFalse,
        );
        expect(ovaSkipCache.readMalIdCalls, 0);
        expect(ovaSkipCache.queriedEpisodeNumbers, isEmpty);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // Decimal episode '第12.5集' resolves episodeNumber: '12.5'.
        const decimalEp = MergedEpisode(
          sourceId: 'xifan',
          episode: _TestEpisode('xifan', '第12.5集'),
        );
        final decimalSkipCache = _RecordingSkipCacheRepository();
        fakePlatform = FakePlatformPlayer();
        player = Player(platformPlayer: fakePlatform);

        await tester.pumpWidget(
          buildHarness(
            initialEpisode: decimalEp,
            overrideEpisodes: const [ep1, decimalEp],
            skipCacheRepository: decimalSkipCache,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(decimalSkipCache.queriedEpisodeNumbers, ['12.5']);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'suppresses autoSkipOp on interim 0:00 open ticks and programmatic resume/switch/cast seeks into OP head window while preserving fresh 0:00 OP auto-skip',
      (tester) async {
        // 1. Interim 0:00.2 tick emitted during _openCandidate before _maybeResumePosition()
        // on a 0:00 cold-open OP must NOT fire SeekTo(90s) or show skip-undo-pill.
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': false,
          'playback_position_$subjectId::xifan::第01集': 45000,
        });
        fakePlatform = _InterimTickOnOpenPlatformPlayer(
          openDuration: const Duration(seconds: 1420),
        );
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'OP', 'time': 0.0},
          {'title': 'Part A', 'time': 90.0},
        ]);
        player = Player(platformPlayer: fakePlatform);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(fakePlatform.seeks, [const Duration(seconds: 45)]);
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // 2. Resuming into [op.start, op.start + 4s] (32s inside OP [30s..120s]),
        // switching candidate at 32s, and AirPlay cast-deactivation at 32s must NOT auto-skip.
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': false,
          'playback_position_$subjectId::xifan::第01集': 32000,
        });
        fakePlatform = FakePlatformPlayer();
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Part A', 'time': 120.0},
        ]);
        player = Player(platformPlayer: fakePlatform);

        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideCandidatesForInitial: const [
              XifanPlaybackSource(url: 'https://cdn.example.com/ep1-a.m3u8'),
              XifanPlaybackSource(url: 'https://cdn.example.com/ep1-b.m3u8'),
            ],
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // Saved resume landed at 32s; subsequent tick at 33s (still in [30s, 34s])
        // shows manual skip pill instead of auto-skipping to 120s.
        expect(fakePlatform.seeks, [const Duration(seconds: 32)]);
        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(seconds: 33));
        await tester.pump();
        expect(fakePlatform.seeks, isEmpty);
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);
        expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);

        // Switching candidate while at 33s seeks to 33s without auto-skipping on 33.5s tick.
        tester
            .widget<PlayerBottomBar>(find.byType(PlayerBottomBar))
            .onLineSwitch!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('线路 2'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(fakePlatform.seeks, [const Duration(seconds: 33)]);
        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(
          const Duration(seconds: 33, milliseconds: 500),
        );
        await tester.pump();
        expect(fakePlatform.seeks, isEmpty);
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);

        // AirPlay cast activation and deactivation back into [30s, 34s] (31s)
        // seeks to 31s without auto-skipping on subsequent 32s tick.
        castChannel.controller.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        fakePlatform.seeks.clear();
        castChannel.controller.add(
          const CastEvent(
            type: CastEventType.deactivated,
            lastPositionMs: 31000,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(fakePlatform.seeks, [const Duration(seconds: 31)]);

        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(seconds: 32));
        await tester.pump();
        expect(fakePlatform.seeks, isEmpty);
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        // 3. Fresh episode with NO saved resume position and 0:00 OP still
        // evaluates normal ticks in [0:00, 0:04] right after _openCandidate clears.
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': false,
        });
        fakePlatform = FakePlatformPlayer();
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'OP', 'time': 0.0},
          {'title': 'Part A', 'time': 90.0},
        ]);
        player = Player(platformPlayer: fakePlatform);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        fakePlatform.seeks.clear();
        fakePlatform.emitPosition(const Duration(milliseconds: 500));
        await tester.pump();

        expect(fakePlatform.seeks, [const Duration(seconds: 90)]);
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'auto-dismisses skip-undo-pill after 5s with zero subsequent position ticks for both autoSkipOp and cross-episode autoSkipEd',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': true,
          'playback_pref_auto_play_next': true,
        });
        fakePlatform.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Main', 'time': 120.0},
          {'title': 'ED', 'time': 1330.0},
        ]);

        await tester.pumpWidget(buildHarness(initialEpisode: ep1));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        fakePlatform.emitDuration(const Duration(seconds: 1420));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));

        // 1. Trigger autoSkipOp, emit NO further position ticks, pump 6s -> banner auto-dismisses.
        fakePlatform.emitPosition(const Duration(seconds: 29));
        await tester.pump();
        fakePlatform.emitPosition(const Duration(seconds: 31));
        await tester.pump();

        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);
        expect(find.text('已自动跳过片头'), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);

        // 2. Trigger autoSkipEd next-episode jump while Episode 2 buffers with zero ticks -> banner auto-dismisses.
        fakePlatform.emitPosition(const Duration(seconds: 1329));
        await tester.pump();
        fakePlatform.emitPosition(const Duration(seconds: 1332));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(
          Uri.decodeFull((fakePlatform.lastOpened as Media).uri),
          contains('第02集'),
        );
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);
        expect(find.text('已自动跳过片尾'), findsOneWidget);

        // Zero position ticks emitted on Episode 2 while buffering > 5s:
        await tester.pump(const Duration(seconds: 6));
        expect(find.byKey(const Key('skip-undo-pill')), findsNothing);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });

  group('DLNA casting integration', () {
    const xiaomiTv = DlnaDevice(
      usn: 'uuid:xiaomi-tv-1',
      friendlyName: '客厅小米电视',
      modelName: 'MiTV-55',
      locationUrl: 'http://192.168.1.20:49152/description.xml',
      avTransportControlUrl:
          'http://192.168.1.20:49152/upnp/control/AVTransport1',
    );

    testWidgets(
      'DLNA discovery -> connect -> progress -> seek -> disconnect -> local resume',
      (tester) async {
        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideCandidatesForInitial: const [
              XifanPlaybackSource(url: 'https://cdn.example.com/ep1.m3u8'),
            ],
            overrideDlnaDiscoveryService: _FakeDlnaDiscoveryService(const [
              xiaomiTv,
            ]),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('投屏'), findsOneWidget);
        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(CastDeviceSheet), findsOneWidget);
        expect(find.text('客厅小米电视'), findsOneWidget);

        await tester.tap(find.text('客厅小米电视'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(CastDeviceSheet), findsNothing);
        expect(dlnaCastEngine.startCastCalls, hasLength(1));
        expect(
          dlnaCastEngine.startCastCalls.single.url,
          'https://cdn.example.com/ep1.m3u8',
        );
        expect(dlnaCastEngine.startCastCalls.single.device, xiaomiTv);
        expect(fakePlatform.state.playing, isFalse);
        expect(find.byType(CastPlaceholder), findsOneWidget);
        expect(find.text('正在投屏到 客厅小米电视'), findsOneWidget);
        expect(find.text('结束投屏'), findsOneWidget);
        expect(find.text('投屏中 · 客厅小米电视'), findsOneWidget);

        dlnaCastEngine.emit(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 60000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('01:00 / 24:00'), findsOneWidget);

        tester
            .widget<CastPlaceholder>(find.byType(CastPlaceholder))
            .onSeek(const Duration(seconds: 90));
        await tester.pump();
        expect(dlnaCastEngine.seekCallsMs, [90000]);
        expect(castChannel.seekCallsMs, isEmpty);

        // CastPlaceholder play/pause button and NowPlaying remote commands route to DlnaCastEngine.
        await tester.tap(find.byIcon(Icons.pause));
        await tester.pump();
        expect(dlnaCastEngine.pauseCalls, 1);
        expect(find.byIcon(Icons.play_arrow), findsOneWidget);

        nowPlayingChannel.remoteEvents.add(
          const NowPlayingRemoteEvent(type: NowPlayingRemoteActionType.play),
        );
        await tester.pump();
        expect(dlnaCastEngine.playCalls, 1);

        // Keyboard transport shortcuts (Space, ArrowLeft, ArrowRight tap & hold, P) route to CastController without touching local player or 3.0x fast-forward.
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(dlnaCastEngine.pauseCalls, 2);
        expect(fakePlatform.state.playing, isFalse);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(dlnaCastEngine.playCalls, 2);
        expect(fakePlatform.state.playing, isFalse);

        dlnaCastEngine.seekCallsMs.clear();
        fakePlatform.seeks.clear();
        // castState.positionMs is currently 60000 (from last progress event): ArrowLeft -> 50000ms.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(dlnaCastEngine.seekCallsMs, [50000]);
        expect(fakePlatform.seeks, isEmpty);

        // Holding ArrowRight while casting seeks +10s (60000 + 10000 = 70000ms) on KeyDown without triggering 3.0x fast-forward or duplicate seek on KeyUp.
        dlnaCastEngine.seekCallsMs.clear();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('3.0x 快进中 ⏩'), findsNothing);
        expect(fakePlatform.state.rate, 1.0);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(dlnaCastEngine.seekCallsMs, [70000]);
        expect(fakePlatform.seeks, isEmpty);

        // Pressing P while casting does not enter mini-player.
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await tester.pump();
        expect(desktopWindowChannel.mini, isFalse);

        // Boundary clamping on ArrowLeft (< 0 -> 0ms) and ArrowRight (> durationMs -> durationMs).
        dlnaCastEngine.emit(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 4000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await tester.pump();
        dlnaCastEngine.seekCallsMs.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(dlnaCastEngine.seekCallsMs, [0]);

        dlnaCastEngine.emit(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 1435000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await tester.pump();
        dlnaCastEngine.seekCallsMs.clear();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(dlnaCastEngine.seekCallsMs, [1440000]);

        dlnaCastEngine.emit(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 120000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text('02:00 / 24:00'), findsOneWidget);

        fakePlatform.seeks.clear();
        await tester.tap(find.byKey(const Key('cast-disconnect-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(dlnaCastEngine.stopCalls, 1);
        expect(find.byType(CastPlaceholder), findsNothing);
        expect(fakePlatform.seeks, contains(const Duration(seconds: 120)));
        expect(fakePlatform.state.playing, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'DLNA casting with LocalFilePlaybackSource routes proxy URL from LanCastProxyServer',
      (tester) async {
        final lanProxy = _FakeLanCastProxyServer();
        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideCandidatesForInitial: const [
              LocalFilePlaybackSource('/tmp/offline_ep1.mp4'),
            ],
            lanProxyServer: lanProxy,
            overrideDlnaDiscoveryService: _FakeDlnaDiscoveryService(const [
              xiaomiTv,
            ]),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(find.text('客厅小米电视'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(dlnaCastEngine.startCastCalls, hasLength(1));
        expect(
          dlnaCastEngine.startCastCalls.single.url,
          'http://192.168.1.50:54321/cast/token-1/stream',
        );
        expect(find.text('正在投屏到 客厅小米电视'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'episode switch during active DLNA cast advances TV to Episode 2 at positionMs 0 without dropping cast mode',
      (tester) async {
        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideEpisodes: const [ep1, ep2],
            overrideCandidatesByEpisode: const {
              ep1: [
                XifanPlaybackSource(url: 'https://cdn.example.com/ep1.m3u8'),
              ],
              ep2: [
                XifanPlaybackSource(url: 'https://cdn.example.com/ep2.m3u8'),
              ],
            },
            overrideDlnaDiscoveryService: _FakeDlnaDiscoveryService(const [
              xiaomiTv,
            ]),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        await tester.tap(find.text('客厅小米电视'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(dlnaCastEngine.startCastCalls, hasLength(1));
        expect(
          dlnaCastEngine.startCastCalls.first.url,
          'https://cdn.example.com/ep1.m3u8',
        );

        await tester.tap(find.byIcon(Icons.skip_next_rounded));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(dlnaCastEngine.startCastCalls, hasLength(2));
        expect(
          dlnaCastEngine.startCastCalls.last.url,
          'https://cdn.example.com/ep2.m3u8',
        );
        expect(dlnaCastEngine.startCastCalls.last.positionMs, 0);
        expect(dlnaCastEngine.startCastCalls.last.device, xiaomiTv);
        expect(dlnaCastEngine.stopCalls, 0);
        expect(find.byType(CastPlaceholder), findsOneWidget);
        expect(find.text('正在投屏到 客厅小米电视'), findsOneWidget);
        expect(find.textContaining('第02集'), findsOneWidget);
        expect(fakePlatform.state.playing, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'supports DLNA -> AirPlay backend switch with position carryover, sheet disconnect, and DLNA start failure SnackBar',
      (tester) async {
        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideCandidatesForInitial: const [
              XifanPlaybackSource(url: 'https://cdn.example.com/ep1.m3u8'),
            ],
            overrideDlnaDiscoveryService: _FakeDlnaDiscoveryService(const [
              xiaomiTv,
            ]),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // 1. Pause local video first, then simulate DLNA startup failure:
        //    must show ONLY ONE SnackBar and must NOT unpause local playback!
        await player.pause();
        await tester.pump();
        expect(fakePlatform.state.playing, isFalse);

        dlnaCastEngine.startCastError = StateError('SOAP 500');
        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('客厅小米电视'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.byType(SnackBar), findsOneWidget);
        expect(find.textContaining('投屏启动失败：'), findsOneWidget);
        expect(find.byType(CastPlaceholder), findsNothing);
        expect(fakePlatform.state.playing, isFalse);
        ScaffoldMessenger.of(
          tester.element(find.byType(PlayerScreen)),
        ).hideCurrentSnackBar();
        await tester.pump(const Duration(milliseconds: 300));

        // 2. Clear error and connect to DLNA -> emit progress at 95s -> switch to AirPlay -> starts AirPlay at 95s!
        dlnaCastEngine.startCastError = null;
        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('客厅小米电视'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('正在投屏到 客厅小米电视'), findsOneWidget);

        dlnaCastEngine.emit(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 95000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await tester.pump();

        castChannel.controller.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(dlnaCastEngine.stopCalls, 1);
        expect(castChannel.startedUrls, ['https://cdn.example.com/ep1.m3u8']);
        expect(castChannel.startedPositionsMs, [95000]);
        expect(find.text('正在投屏到 Apple TV'), findsOneWidget);

        castChannel.controller.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 110000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await tester.pump();

        // 3. Reopen CastDeviceSheet while casting and disconnect via sheet-cast-disconnect-button:
        //    invokes stopCast(), preserves resume at 110s despite trailing deactivated(0),
        //    and re-stages prepareCast on macOS!
        castChannel.preparedUrls.clear();
        fakePlatform.seeks.clear();
        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('当前正在投屏到 Apple TV'), findsOneWidget);

        await tester.tap(find.byKey(const Key('sheet-cast-disconnect-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(castChannel.stopCastCalls, 1);
        expect(find.byType(CastDeviceSheet), findsNothing);
        expect(find.byType(CastPlaceholder), findsNothing);
        expect(fakePlatform.seeks, contains(const Duration(seconds: 110)));
        expect(fakePlatform.state.playing, isTrue);
        if (Platform.isMacOS) {
          expect(castChannel.preparedUrls, [
            'https://cdn.example.com/ep1.m3u8',
          ]);
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'DLNA natural episode EOF auto-advances to Episode 2 with play:false locally and re-casts onto TV without exiting cast mode',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_position_$subjectId::xifan::第01集': 120000,
        });
        await tester.pumpWidget(
          buildHarness(
            initialEpisode: ep1,
            overrideEpisodes: const [ep1, ep2],
            overrideCandidatesByEpisode: const {
              ep1: [
                XifanPlaybackSource(url: 'https://cdn.example.com/ep1.m3u8'),
              ],
              ep2: [
                XifanPlaybackSource(url: 'https://cdn.example.com/ep2.m3u8'),
              ],
            },
            overrideDlnaDiscoveryService: _FakeDlnaDiscoveryService(const [
              xiaomiTv,
            ]),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        await tester.tap(find.byKey(const Key('cast-top-bar-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.text('客厅小米电视'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        expect(dlnaCastEngine.startCastCalls, hasLength(1));
        expect(find.byType(CastPlaceholder), findsOneWidget);

        fakePlatform.openPlayFlags.clear();

        // Emit natural DLNA EOF progress snapshot (positionMs == durationMs, isPlaying: false).
        dlnaCastEngine.emit(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 1440000,
            durationMs: 1440000,
            isPlaying: false,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));

        // Episode 2 opened with play: false (zero local audio blip) and cast onto TV at 0ms without dropping cast mode!
        expect(fakePlatform.openPlayFlags, [false]);
        expect(fakePlatform.state.playing, isFalse);
        expect(dlnaCastEngine.stopCalls, 0);
        expect(dlnaCastEngine.startCastCalls, hasLength(2));
        expect(
          dlnaCastEngine.startCastCalls.last.url,
          'https://cdn.example.com/ep2.m3u8',
        );
        expect(dlnaCastEngine.startCastCalls.last.positionMs, 0);
        expect(dlnaCastEngine.startCastCalls.last.device, xiaomiTv);
        expect(find.byType(CastPlaceholder), findsOneWidget);
        expect(find.textContaining('第02集'), findsOneWidget);

        // Episode 1's saved resume position was cleared (not overwritten with 1440000).
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getInt('playback_position_$subjectId::xifan::第01集'),
          isNull,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  });
}
