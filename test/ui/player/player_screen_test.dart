// test/ui/player/player_screen_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:animeko_flutter/data/download/downloaded_episode_repository.dart';
import 'package:animeko_flutter/data/play/airplay_cast_channel.dart';
import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:animeko_flutter/data/play/last_played_episode_storage.dart';
import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:animeko_flutter/domain/download/download_queue_controller.dart';
import 'package:animeko_flutter/domain/download/local_file_playback_source.dart';
import 'package:animeko_flutter/domain/media/media_registry.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/episode_play_controller.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/domain/subject/subject_episode_progress_controller.dart';
import 'package:animeko_flutter/domain/subject/subject_main_episodes_controller.dart';
import 'package:animeko_flutter/platform/wakelock_service.dart';
import 'package:animeko_flutter/ui/player/player_screen.dart';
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
  int clearPreparedCalls = 0;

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
  Future<void> pause() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> seek(int positionMs) async {}

  @override
  Future<void> setButtonFrame({
    required double x,
    required double y,
    required double width,
    required double height,
  }) async {}

  @override
  Future<void> setButtonVisible(bool visible) async {}

  @override
  Future<void> startCast({
    required String url,
    required Map<String, String> headers,
    required int positionMs,
  }) async {
    startedUrls.add(url);
  }

  void dispose() {
    controller.close();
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
  late List<String> wakelockCalls;
  late List<int> autoMarkedIds;
  late List<BoxFit> observedVideoFits;
  late List<bool> fullscreenTransitions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakePlatform = FakePlatformPlayer();
    player = Player(platformPlayer: fakePlatform);
    castChannel = _FakeAirPlayCastChannel();
    wakelockCalls = <String>[];
    autoMarkedIds = <int>[];
    observedVideoFits = <BoxFit>[];
    fullscreenTransitions = <bool>[];
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    castChannel.dispose();
  });

  Widget buildHarness({
    MergedEpisode initialEpisode = ep1,
    List<MediaPlaybackSource>? overrideCandidatesForInitial,
    Future<Directory?> Function()? downloadsDirectoryProvider,
    SubtitleFilePicker? subtitleFilePicker,
  }) {
    return ProviderScope(
      overrides: [
        wakelockServiceProvider.overrideWithValue(
          WakelockService(
            enableFn: () async => wakelockCalls.add('enable'),
            disableFn: () async => wakelockCalls.add('disable'),
          ),
        ),
        airPlayCastChannelProvider.overrideWithValue(castChannel),
        mediaSourcesProvider.overrideWithValue(const [
          _TestMediaSource('xifan', '稀饭动漫'),
        ]),
        subjectEpisodesControllerProvider(
          subjectId: subjectId,
          subjectName: subjectName,
        ).overrideWith(() => _StubSubjectEpisodesController(allMerged)),
        subjectMainEpisodesControllerProvider(
          subjectId: subjectId,
        ).overrideWith(() => _StubMainEpisodesController(bangumiEpisodes)),
        subjectEpisodeProgressControllerProvider(
          subjectId,
        ).overrideWith(() => _RecordingProgressController(autoMarkedIds)),
        downloadQueueControllerProvider.overrideWith(_StubQueueController.new),
        for (final ep in allMerged) ...[
          episodePlayControllerProvider(
            episode: ep,
            subjectId: subjectId,
          ).overrideWith(
            () => _StubEpisodePlayController(
              ep == initialEpisode && overrideCandidatesForInitial != null
                  ? overrideCandidatesForInitial
                  : [
                      _TestPlaybackSource(
                        'https://cdn.example.com/${ep.title}.mp4',
                      ),
                    ],
            ),
          ),
          downloadedEpisodeForEpisodeProvider(
            subjectId,
            ep.title,
          ).overrideWith((ref) async => false),
        ],
      ],
      child: MaterialApp(
        home: PlayerScreen(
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
        ),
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
      expect(find.text('AirPlay 投屏'), findsOneWidget);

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
    'shows unsupported-cast capsule and SnackBar with quick source-drawer action on macOS',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      await tester.pumpWidget(buildHarness(initialEpisode: ep1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final unsupportedBtn = find.byKey(const Key('unsupported-cast-button'));
      expect(unsupportedBtn, findsOneWidget);
      expect(find.text('不可投屏'), findsOneWidget);

      await tester.tap(unsupportedBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.textContaining('不支持直接 AirPlay 投屏'), findsOneWidget);
      expect(find.text('切换片源'), findsOneWidget);

      await tester.tap(find.text('切换片源'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('选集'), findsWidgets);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
