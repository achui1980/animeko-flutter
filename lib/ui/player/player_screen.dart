// lib/ui/player/player_screen.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerHoverEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
        DeviceOrientation,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        KeyUpEvent,
        LogicalKeyboardKey,
        SystemChrome,
        SystemUiMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../app/theme/app_theme.dart';
import '../../data/download/downloaded_episode_repository.dart';
import '../../data/play/airplay_cast_channel.dart';
import '../../data/play/anime4k_shader_manager.dart';
import '../../data/play/aniskip_api.dart';
import '../../data/play/desktop_window_channel.dart';
import '../../data/play/dlna_models.dart';
import '../../data/play/lan_cast_proxy_server.dart';
import '../../data/play/last_played_episode_storage.dart';
import '../../data/play/now_playing_channel.dart';
import '../../data/play/playback_position_storage.dart';
import '../../data/play/watch_history_storage.dart';
import '../../data/rss/rss_media_source.dart';
import '../../data/settings/playback_preferences_storage.dart';
import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../data/subject/subject_episode_models.dart';
import '../../data/torrent/rqbit_engine.dart';
import '../../data/torrent/torrent_playback_source.dart';
import '../../domain/download/download_queue_controller.dart';
import '../../domain/download/download_source_resolver.dart';
import '../../domain/download/local_file_playback_source.dart';
import '../../domain/media/media_registry.dart';
import '../../domain/media/media_source.dart';
import '../../domain/play/cast_controller.dart';
import '../../domain/play/cast_eligibility.dart';
import '../../domain/play/cast_state.dart';
import '../../domain/play/episode_play_controller.dart';
import '../../domain/play/episode_skip_controller.dart';
import '../../domain/play/episode_source_matcher.dart';
import '../../domain/play/skip_prompt_engine.dart';
import '../../domain/play/skip_segment.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/settings/playback_speed_controller.dart';
import '../../domain/settings/proxy_settings_controller.dart';
import '../../domain/subject/continue_watching_controller.dart';
import '../../domain/subject/subject_episode_progress_controller.dart';
import '../../domain/subject/subject_main_episodes_controller.dart';
import '../../domain/subject/watching_collection_progress_controller.dart';
import '../../platform/wakelock_service.dart';
import '../common/error_retry_view.dart';
import '../download/download_badge_button.dart';
import '../home/trending_carousel.dart' show isDesktopPlatform;
import '../subject/episode_source_grid.dart';
import 'cast_device_sheet.dart';
import 'cast_placeholder.dart';
import 'line_switch_sheet.dart';
import 'mini_player_overlay.dart';
import 'player_bottom_bar.dart';
import 'player_top_bar.dart';
import 'skip_segment_overlay_pill.dart';
import 'track_switch_sheet.dart';

/// Playback speed presets offered in the speed-selection menu.
const _playbackSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// Temporary speed applied while holding the video surface or Right Arrow.
const _temporaryFastForwardRate = 3.0;

/// Minimum media duration before 85% progress triggers Bangumi auto-mark.
const _minAutoMarkDuration = Duration(seconds: 60);

/// Below this, resuming would be indistinguishable from starting over, so
/// don't bother seeking (and don't bother persisting positions this
/// small either -- see `_savePosition`).
const _minResumePosition = Duration(seconds: 5);

/// Cycle order for video aspect ratio fit modes.
const _videoFitCycle = [BoxFit.contain, BoxFit.cover, BoxFit.fill];

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.episode,
    required this.subjectId,
    required this.subjectName,
    @visibleForTesting this.debugPlayer,
    @visibleForTesting this.debugVideoBuilder,
    @visibleForTesting this.debugDownloadsDirectoryProvider,
    @visibleForTesting this.debugSubtitleFilePicker,
    @visibleForTesting this.debugFullscreenCallback,
  });

  final MergedEpisode episode;

  /// Together with [subjectName], used to look up the full episode list
  /// (via [subjectEpisodesControllerProvider]) so playback can
  /// auto-advance to the next episode from the same source when the
  /// current one finishes -- see `_maybePlayNextEpisode`.
  final int subjectId;
  final String subjectName;

  /// Optional test-only hooks so widget tests can drive [PlayerScreen]
  /// end-to-end without loading native libmpv or platform file dialogs.
  final Player? debugPlayer;
  final Widget Function(BuildContext context, BoxFit fit)? debugVideoBuilder;
  final Future<Directory?> Function()? debugDownloadsDirectoryProvider;
  final SubtitleFilePicker? debugSubtitleFilePicker;
  final Future<void> Function(bool enterFullscreen)? debugFullscreenCallback;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player = widget.debugPlayer ?? Player();
  late final VideoController? _controller = widget.debugVideoBuilder == null
      ? VideoController(_player)
      : null;
  late MergedEpisode _currentEpisode;

  /// Set when media_kit reports a playback error *after* a source was
  /// already opened successfully.
  String? _playbackError;

  /// Whether the underlying media_kit `Player` is currently buffering.
  bool _isBuffering = true;

  List<MediaPlaybackSource>? _candidates;
  int _candidateIndex = 0;
  bool _isOpeningCandidate = false;
  int _openCandidateGeneration = 0;
  bool _isSwitchingCandidate = false;
  String? _openingOrOpenedPositionKey;

  /// Optimistic local mirror of the active cast receiver's play/pause state.
  bool _castIsPlaying = true;
  bool _isCasting = false;
  bool _castCompletionHandled = false;
  bool _modalSheetOpen = false;
  bool _suppressDuplicateCastFailedSnackBar = false;
  String? _lastPreparedCastUrl;

  StreamSubscription<bool>? _completedSubscription;
  StreamSubscription<bool>? _bufferingSubscription;
  StreamSubscription<String>? _errorSubscription;
  StreamSubscription<bool>? _playingSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  StreamSubscription<double>? _rateSubscription;
  StreamSubscription<NowPlayingRemoteEvent>? _nowPlayingSubscription;

  Timer? _bufferTimeoutTimer;
  bool _hasAdvancedToNextEpisode = false;
  bool _drawerOpen = false;
  bool _controlsVisible = true;
  Timer? _hideControlsTimer;

  Timer? _savePositionTimer;
  Timer? _nowPlayingCooldownTimer;
  bool? _lastNowPlayingCanNext;
  bool? _lastNowPlayingCanPrevious;

  // --- Playback preferences, aspect ratio, subtitle delay, fullscreen, mini-player ---
  PlaybackPreferencesStorage? _playbackPrefs;
  double _currentSpeed = 1.0;
  bool _initialSpeedLoaded = false;
  SubtitleStylePreferences _subtitleStyle = SubtitleStylePreferences.defaults;
  Anime4kPreset _anime4kPreset = Anime4kPreset.off;
  bool _playbackStylesLoaded = false;
  double _subDelaySeconds = 0.0;
  BoxFit _videoFit = BoxFit.contain;
  bool _isFullscreen = false;
  bool _isMiniPlayer = false;

  // --- Volume/brightness & mute state (0.0-1.0 fraction) ---
  double _volume = 1.0;
  double _preMuteVolume = 1.0;
  bool _isMuted = false;
  double _brightness = 1.0;
  bool _showVolumeHud = false;
  bool _showBrightnessHud = false;
  double? _dragStartX;
  Timer? _hudHideTimer;

  // --- Double-tap, horizontal seek preview, & 3.0x fast-forward state ---
  Offset? _lastDoubleTapLocalPosition;
  Duration _seekDragStartPosition = Duration.zero;
  double _seekDragDeltaPx = 0.0;
  Duration? _seekPreviewPosition;
  bool _isTempFastForward = false;
  double? _speedBeforeFastForward;
  Timer? _rightArrowHoldTimer;
  bool _rightArrowFastForwardActive = false;

  // --- Screenshot feedback ---
  bool _screenshotFlash = false;
  Timer? _screenshotFlashTimer;

  // --- Cached episodes & deduplication for WatchHistory / Auto-mark ---
  List<MergedEpisode>? _mergedEpisodes;
  List<SubjectEpisode>? _bangumiEpisodes;
  final Set<String> _autoMarkedEpisodeKeys = <String>{};
  bool _isDisposing = false;

  // --- Auto OP/ED skip prompt & undo state ---
  final SkipPromptEngine _skipPromptEngine = SkipPromptEngine();
  ActiveSkipPrompt? _activeSkipPrompt;
  UndoSkipBanner? _undoSkipBanner;
  Timer? _undoExpiryTimer;
  ({MergedEpisode originEpisode, UndoSkipBanner banner})? _crossEpisodeUndo;
  ({String positionKey, Duration targetPosition, String dismissedSegmentId})?
  _pendingUndoRestore;

  // --- LAN Cast Proxy & BT Live Telemetry ---
  final Map<MediaPlaybackSource, String> _cachedProxyUrls =
      <MediaPlaybackSource, String>{};
  final Map<MediaPlaybackSource, Future<String?>> _pendingProxyRegistrations =
      <MediaPlaybackSource, Future<String?>>{};
  bool _lanProxyUnavailable = false;
  Timer? _btStatsTimer;
  TorrentLiveStats? _btStats;

  /// Cached dependencies captured in `initState` so `dispose()` never calls
  /// `ref.read` after unmount begins.
  late final Future<PlaybackPositionStorage> _storageFuture;
  late final Future<PlaybackPreferencesStorage> _playbackPreferencesFuture;
  late final Future<WatchHistoryStorage> _watchHistoryStorageFuture;
  late final Future<LastPlayedEpisodeStorage> _lastPlayedStorageFuture;
  late final AirPlayCastChannel _castChannel;
  late final LanCastProxyServer _lanCastProxyServer;
  late final WakelockService _wakelockService;
  late final DesktopWindowChannel _desktopWindowChannel;
  late final NowPlayingChannel _nowPlayingChannel;
  late final Anime4kShaderManager _anime4kShaderManager;
  String? _resolvedSubjectImageUrl;
  Future<void>? _coverFetchFuture;

  String get _positionKey =>
      '${widget.subjectId}::${_currentEpisode.sourceId}::${_currentEpisode.title}';

  String get _displayTitle => _currentEpisode.title;

  String _headerTitle() => '${widget.subjectName} · ${_currentEpisode.title}';

  @override
  void initState() {
    super.initState();
    _currentEpisode = widget.episode;
    _storageFuture = ref.read(playbackPositionStorageProvider.future);
    _playbackPreferencesFuture = ref.read(
      playbackPreferencesStorageProvider.future,
    );
    _watchHistoryStorageFuture = ref.read(watchHistoryStorageProvider.future);
    _lastPlayedStorageFuture = ref.read(
      lastPlayedEpisodeStorageProvider.future,
    );
    _castChannel = ref.read(airPlayCastChannelProvider);
    _lanCastProxyServer = ref.read(lanCastProxyServerProvider);
    _wakelockService = ref.read(wakelockServiceProvider);
    _desktopWindowChannel = ref.read(desktopWindowChannelProvider);
    _nowPlayingChannel = ref.read(nowPlayingChannelProvider);
    _anime4kShaderManager = ref.read(anime4kShaderManagerProvider);
    _isCasting = ref.read(castControllerProvider).status == CastStatus.casting;

    unawaited(
      _playbackPreferencesFuture.then((prefs) {
        _playbackPrefs = prefs;
        final initialSubtitleStyle = prefs.getSubtitleStyle();
        final initialAnime4k = prefs.getAnime4kPreset();
        if (mounted) {
          setState(() {
            if (!_initialSpeedLoaded) {
              _currentSpeed = prefs.defaultSpeed;
            }
            if (!_playbackStylesLoaded) {
              _subtitleStyle = initialSubtitleStyle;
              _anime4kPreset = initialAnime4k;
              _playbackStylesLoaded = true;
            }
          });
        }
        unawaited(_applyMpvVisualPreferences());
      }),
    );

    _nowPlayingSubscription = _nowPlayingChannel.events.listen(
      _handleNowPlayingEvent,
    );

    _playingSubscription = _player.stream.playing.listen((playing) {
      if (_isDisposing || !mounted) return;
      _syncWakelock(isPlaying: playing);
      _pushNowPlayingMetadata(force: true);
    });
    _positionSubscription = _player.stream.position.listen(_onPositionChanged);
    _durationSubscription = _player.stream.duration.listen((duration) {
      if (_isDisposing || !mounted) return;
      _pushNowPlayingMetadata(force: true);
      unawaited(_refreshMpvSkipChapters(duration));
    });
    _rateSubscription = _player.stream.rate.listen((_) {
      if (_isDisposing || !mounted) return;
      _pushNowPlayingMetadata(force: true);
    });
    _bufferingSubscription = _player.stream.buffering.listen((buffering) {
      if (mounted) setState(() => _isBuffering = buffering);
      if (buffering) {
        _bufferTimeoutTimer ??= Timer(
          const Duration(seconds: 30),
          _handleBufferTimeout,
        );
      } else {
        _bufferTimeoutTimer?.cancel();
        _bufferTimeoutTimer = null;
      }
    });
    _errorSubscription = _player.stream.error.listen((message) {
      if (!mounted) return;
      final candidates = _candidates;
      if (candidates == null) return;
      if (_candidateIndex + 1 < candidates.length) {
        final previousCandidate = candidates[_candidateIndex];
        _candidateIndex++;
        unawaited(previousCandidate.dispose());
        unawaited(_syncPreparedCastCandidate());
        _openCandidate(candidates[_candidateIndex]).catchError((Object e) {
          if (mounted) setState(() => _playbackError = e.toString());
        });
        return;
      }
      setState(() => _playbackError = message);
    });
    _completedSubscription = _player.stream.completed.listen((completed) {
      if (completed) {
        unawaited(_clearSavedPosition());
        unawaited(_maybePlayNextEpisode());
      }
    });
    _savePositionTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_savePosition()),
    );
    unawaited(_safeSetSystemVolumeUi(false));
    unawaited(_initVolumeAndBrightness());
    unawaited(
      _syncEpisodeHistory(
        episode: _currentEpisode,
        positionMs: 0,
        durationMs: 0,
      ),
    );
    unawaited(Future.microtask(() => _pushNowPlayingMetadata(force: true)));
    _scheduleHideControls();
  }

  void _syncWakelock({bool? isPlaying}) {
    if (_isDisposing) return;
    unawaited(
      _wakelockService.updateForPlayback(
        isPlaying: isPlaying ?? _player.state.playing,
        isCasting: _isCasting,
      ),
    );
  }

  void _togglePlayPause() {
    if (_isCasting) {
      final castNotifier = ref.read(castControllerProvider.notifier);
      if (_castIsPlaying) {
        unawaited(castNotifier.pause());
      } else {
        unawaited(castNotifier.play());
      }
      if (mounted) {
        setState(() => _castIsPlaying = !_castIsPlaying);
      }
      _pushNowPlayingMetadata(force: true);
      return;
    }
    unawaited(_player.playOrPause());
  }

  void _handleNowPlayingEvent(NowPlayingRemoteEvent event) {
    if (_isDisposing || !mounted) return;
    switch (event.type) {
      case NowPlayingRemoteActionType.play:
        if (_isCasting) {
          unawaited(ref.read(castControllerProvider.notifier).play());
          setState(() => _castIsPlaying = true);
          _pushNowPlayingMetadata(force: true);
        } else {
          unawaited(_player.play());
        }
      case NowPlayingRemoteActionType.pause:
        if (_isCasting) {
          unawaited(ref.read(castControllerProvider.notifier).pause());
          setState(() => _castIsPlaying = false);
          _pushNowPlayingMetadata(force: true);
        } else {
          unawaited(_player.pause());
        }
      case NowPlayingRemoteActionType.togglePlayPause:
        _togglePlayPause();
      case NowPlayingRemoteActionType.nextTrack:
        _playNextEpisode();
      case NowPlayingRemoteActionType.previousTrack:
        _playPreviousEpisode();
      case NowPlayingRemoteActionType.seek:
        final positionMs = event.positionMs;
        if (positionMs != null) {
          final target = Duration(milliseconds: positionMs);
          _skipPromptEngine.onUserSeek(target);
          if (_isCasting) {
            unawaited(
              ref.read(castControllerProvider.notifier).seek(positionMs),
            );
          } else {
            unawaited(
              _player
                  .seek(target)
                  .then((_) => _pushNowPlayingMetadata(force: true)),
            );
          }
        }
    }
  }

  void _pushNowPlayingMetadata({required bool force}) {
    if (_isDisposing || !mounted) return;
    if (!force && (_nowPlayingCooldownTimer?.isActive ?? false)) {
      return;
    }
    _nowPlayingCooldownTimer?.cancel();
    _nowPlayingCooldownTimer = Timer(const Duration(seconds: 2), () {});

    int positionMs = _player.state.position.inMilliseconds;
    int durationMs = _player.state.duration.inMilliseconds;
    bool isPlaying = _player.state.playing;
    double rate = _player.state.rate;

    if (_isCasting) {
      final castState = ref.read(castControllerProvider);
      if (castState.positionMs > 0) positionMs = castState.positionMs;
      if (castState.durationMs > 0) durationMs = castState.durationMs;
      isPlaying = _castIsPlaying;
      rate = 1.0;
    }

    final canNext = _adjacentEpisode(offset: 1) != null;
    final canPrevious = _adjacentEpisode(offset: -1) != null;
    _lastNowPlayingCanNext = canNext;
    _lastNowPlayingCanPrevious = canPrevious;

    unawaited(
      _nowPlayingChannel
          .updateMetadata(
            NowPlayingMetadata(
              title: _displayTitle,
              artist: widget.subjectName,
              durationMs: durationMs,
              positionMs: positionMs,
              isPlaying: isPlaying,
              rate: rate,
              canNext: canNext,
              canPrevious: canPrevious,
            ),
          )
          .catchError((_) {}),
    );
  }

  Future<void> _setMpvProperty(String key, String value) async {
    try {
      final dynamic platform = _player.platform;
      await platform.setProperty(key, value);
    } on Object {
      // Best-effort on non-mpv or headless backends.
    }
  }

  Future<void> _applyMpvVisualPreferences() async {
    if (_isDisposing) return;
    await Anime4kShaderManager.applySubtitleStyle(
      _subtitleStyle,
      _setMpvProperty,
    );
    await _anime4kShaderManager.applyToMpvPropertySetter(
      _anime4kPreset,
      _setMpvProperty,
    );
  }

  Future<void> _handleSubtitleStyleChanged(
    SubtitleStylePreferences next,
  ) async {
    if (mounted) {
      setState(() {
        _subtitleStyle = next;
        _playbackStylesLoaded = true;
      });
    } else {
      _subtitleStyle = next;
      _playbackStylesLoaded = true;
    }
    await Anime4kShaderManager.applySubtitleStyle(next, _setMpvProperty);
    final prefs = _playbackPrefs ?? await _playbackPreferencesFuture;
    _playbackPrefs = prefs;
    await prefs.setSubtitleStyle(next);
  }

  Future<void> _handleAnime4kPresetChanged(
    Anime4kPreset next, {
    bool showSnackBar = true,
  }) async {
    if (mounted) {
      setState(() {
        _anime4kPreset = next;
        _playbackStylesLoaded = true;
      });
    } else {
      _anime4kPreset = next;
      _playbackStylesLoaded = true;
    }
    await _anime4kShaderManager.applyToMpvPropertySetter(next, _setMpvProperty);
    final prefs = _playbackPrefs ?? await _playbackPreferencesFuture;
    _playbackPrefs = prefs;
    await prefs.setAnime4kPreset(next);
    if (showSnackBar && mounted && !_isDisposing) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(24, 0, 24, 88),
            content: Text('Anime4K 超分：${next.label}'),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  Future<void> _safeSetSystemVolumeUi(bool visible) async {
    try {
      await FlutterVolumeController.updateShowSystemUI(visible);
    } on Object {
      // Ignore MissingPluginException in tests or unsupported platforms.
    }
  }

  Future<void> _initVolumeAndBrightness() async {
    try {
      final volume = await FlutterVolumeController.getVolume();
      if (volume != null && mounted) {
        setState(() {
          _volume = volume.clamp(0.0, 1.0);
          _isMuted = _volume <= 0.001;
          if (!_isMuted) _preMuteVolume = _volume;
        });
      }
    } on Object {
      // Best-effort only.
    }
    if (isDesktopPlatform()) return;
    try {
      final brightness = await ScreenBrightness().application;
      if (mounted) setState(() => _brightness = brightness);
    } on Object {
      // Best-effort only.
    }
  }

  Future<void> _configureProxy(
    MediaPlaybackSource source,
    String playableUrl,
  ) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    if (source.prefersDirectConnection || _isLoopbackUrl(playableUrl)) {
      await platform.setProperty('http-proxy', '');
      return;
    }
    final proxyUrl = await ref.read(proxySettingsControllerProvider.future);
    if (proxyUrl == null || proxyUrl.isEmpty) return;
    await platform.setProperty('http-proxy', proxyUrl);
  }

  Future<void> _configureDemuxerOptions(MediaPlaybackSource source) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    await platform.setProperty(
      'demuxer-lavf-o',
      source is LocalFilePlaybackSource ? 'allowed_extensions=ALL' : '',
    );
  }

  bool _isLoopbackUrl(String url) {
    final host = Uri.tryParse(url)?.host;
    return host == '127.0.0.1' || host == '::1' || host == 'localhost';
  }

  int? _resolveBangumiEpisodeId(MergedEpisode target) {
    final bangumiEpisodes = _bangumiEpisodes;
    if (bangumiEpisodes == null || bangumiEpisodes.isEmpty) return null;
    final pool = <MergedEpisode>[
      if (_mergedEpisodes != null) ..._mergedEpisodes!,
      target,
    ];
    final index = EpisodeSourceIndex.from(pool);
    for (var i = 0; i < bangumiEpisodes.length; i++) {
      final ep = bangumiEpisodes[i];
      final matches = index.matchesAt(i, episode: ep);
      if (matches.any(
        (m) => m.sourceId == target.sourceId && m.title == target.title,
      )) {
        return ep.episodeId;
      }
    }
    final rawEp = target.episode;
    final parsedNum = rawEp is RssEpisode
        ? rawEp.episodeNumber
        : parseMainEpisodeNumber(target.title);
    if (parsedNum != null) {
      for (final ep in bangumiEpisodes) {
        if (!ep.isMain) continue;
        if (int.tryParse(ep.ep ?? '') == parsedNum || ep.sort == parsedNum) {
          return ep.episodeId;
        }
      }
    }
    return null;
  }

  static final RegExp _cjkSpecialEpisodePattern = RegExp(
    r'总集篇|總集篇|特别篇|特別篇|番外|剧场版|劇場版|特典|预告|預告|小剧场|小劇場',
  );

  static final RegExp _latinSpecialEpisodePattern = RegExp(
    r'(?:^|[^a-zA-Z])(?:sp|ova|oad|oav|pv|cm|ncop|nced)\s*\d{0,3}(?:\.\d+)?(?=$|[^a-zA-Z])',
    caseSensitive: false,
  );

  static final RegExp _standaloneOpEdEpisodePattern = RegExp(
    r'^(?:\[|【)?\s*(?:op|ed)\s*\d{0,2}(?:\.\d+)?\s*(?:\]|】)?$',
    caseSensitive: false,
  );

  static final List<RegExp> _decimalMainEpisodePatterns = <RegExp>[
    RegExp(r'第\s*(\d{1,4}\.\d{1,2})\s*[集话話回幕]'),
    RegExp(
      r'(?:^|[^a-zA-Z])(?:s\d{1,2}\s*)?(?:episode|ep|e)(?:\.\s*|\s+)?(\d{1,4}\.\d{1,2})(?=$|[^a-zA-Z0-9.])',
      caseSensitive: false,
    ),
    RegExp(r'(?:^|[^\d.])(\d{1,4}\.\d{1,2})\s*[集话話回](?=$|[^\d])'),
    RegExp(
      r'[\[【]\s*(\d{1,4}\.\d{1,2})(?:v\d{1,2})?\s*[\]】]',
      caseSensitive: false,
    ),
    RegExp(r'^(\d{1,4}\.\d{1,2})(?:v\d{1,2})?$', caseSensitive: false),
  ];

  String? _currentNormalizedEpisodeNumber() {
    final ep = _currentEpisode.episode;
    if (ep is RssEpisode) {
      return ep.episodeNumber > 0
          ? normalizeAniskipEpisodeNumber(ep.episodeNumber)
          : null;
    }
    final title = _currentEpisode.title.trim();
    if (title.isEmpty) return null;

    final parsed = parseMainEpisodeNumber(title);
    if (parsed != null && parsed > 0) {
      return normalizeAniskipEpisodeNumber(parsed);
    }

    if (_cjkSpecialEpisodePattern.hasMatch(title) ||
        _latinSpecialEpisodePattern.hasMatch(title) ||
        _standaloneOpEdEpisodePattern.hasMatch(title)) {
      return null;
    }

    for (final pattern in _decimalMainEpisodePatterns) {
      final match = pattern.firstMatch(title);
      if (match != null) {
        final decimalValue = double.tryParse(match.group(1)!);
        if (decimalValue != null && decimalValue > 0) {
          return normalizeAniskipEpisodeNumber(decimalValue);
        }
      }
    }
    return null;
  }

  ({int subjectId, String? episodeNumber}) get _skipProviderArgs => (
    subjectId: widget.subjectId,
    episodeNumber: _currentNormalizedEpisodeNumber(),
  );

  Future<void> _refreshMpvSkipChapters(Duration duration) async {
    if (_isDisposing || !mounted || duration <= Duration.zero) return;
    final args = _skipProviderArgs;
    ref
        .read(
          episodeSkipControllerProvider(
            subjectId: args.subjectId,
            episodeNumber: args.episodeNumber,
          ).notifier,
        )
        .updateDuration(duration);
    try {
      final dynamic platform = _player.platform;
      final dynamic rawChapters = await platform.getProperty('chapter-list');
      if (_isDisposing || !mounted || _skipProviderArgs != args) return;
      ref
          .read(
            episodeSkipControllerProvider(
              subjectId: args.subjectId,
              episodeNumber: args.episodeNumber,
            ).notifier,
          )
          .updateMpvChapters(rawChapters, duration: duration);
    } catch (_) {
      // Backend does not expose mpv properties (e.g. non-mpv platform).
    }
  }

  void _executeSkipAction(
    SkipAction action, {
    bool preserveCrossEpisodeUndo = false,
  }) {
    if (_isDisposing || !mounted) return;
    switch (action.type) {
      case SkipActionType.seekTo:
        final target = action.targetPosition;
        if (target == null) return;
        _skipPromptEngine.onUserSeek(target);
        if (_isCasting) {
          unawaited(
            ref
                .read(castControllerProvider.notifier)
                .seek(target.inMilliseconds),
          );
        } else {
          unawaited(_player.seek(target));
        }
      case SkipActionType.nextEpisode:
        final next = _adjacentEpisode(offset: 1);
        if (next != null) {
          _switchToEpisode(
            next,
            preserveCrossEpisodeUndo: preserveCrossEpisodeUndo,
          );
        }
    }
  }

  Future<void> _syncEpisodeHistory({
    required MergedEpisode episode,
    int? positionMs,
    int? durationMs,
  }) async {
    final bangumiEpisodeId = _resolveBangumiEpisodeId(episode);
    if (bangumiEpisodeId != null) {
      final lastPlayed = await _lastPlayedStorageFuture;
      await lastPlayed.set(widget.subjectId, bangumiEpisodeId);
      if (mounted && !_isDisposing) {
        ref.invalidate(continueWatchingProvider(subjectId: widget.subjectId));
      }
    }

    final watchHistory = await _watchHistoryStorageFuture;
    var resolvedImageUrl = _resolvedSubjectImageUrl;
    if (resolvedImageUrl == null || resolvedImageUrl.isEmpty) {
      final existingEntries = await watchHistory.getAll();
      for (final existing in existingEntries) {
        if (existing.subjectId == widget.subjectId &&
            existing.imageUrl != null &&
            existing.imageUrl!.isNotEmpty) {
          resolvedImageUrl = existing.imageUrl;
          break;
        }
      }
    }
    if (resolvedImageUrl != null && resolvedImageUrl.isNotEmpty) {
      _resolvedSubjectImageUrl = resolvedImageUrl;
    }

    final effectivePosMs = positionMs ?? _player.state.position.inMilliseconds;
    final effectiveDurMs = durationMs ?? _player.state.duration.inMilliseconds;
    await watchHistory.upsert(
      WatchHistoryEntry(
        subjectId: widget.subjectId,
        subjectName: widget.subjectName,
        imageUrl: resolvedImageUrl,
        episodeTitle: episode.title,
        sourceId: episode.sourceId,
        bangumiEpisodeId: bangumiEpisodeId,
        positionMs: effectivePosMs < 0 ? 0 : effectivePosMs,
        durationMs: effectiveDurMs < 0 ? 0 : effectiveDurMs,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    invalidateWatchingProgressCache(widget.subjectId);
    if (mounted && !_isDisposing) {
      ref.invalidate(watchingSubjectProgressProvider(widget.subjectId));
    }

    if ((resolvedImageUrl == null || resolvedImageUrl.isEmpty) &&
        mounted &&
        !_isDisposing &&
        _coverFetchFuture == null) {
      _coverFetchFuture = () async {
        try {
          final remote = await ref
              .read(bangumiEpisodeCollectionApiProvider)
              .getSubjectCoverUrl(widget.subjectId);
          if (remote == null || remote.isEmpty) return;
          _resolvedSubjectImageUrl = remote;
          await watchHistory.updateImageUrl(widget.subjectId, remote);
        } catch (_) {
          // Best-effort cover lookup.
        }
      }();
    }
  }

  void _onPositionChanged(Duration position) {
    if (_isDisposing || !mounted) return;
    final duration = _player.state.duration;
    _checkAutoMarkForProgress(position.inMilliseconds, duration.inMilliseconds);
    _pushNowPlayingMetadata(force: false);
    _evaluateSkipTick(position: position, duration: duration);
  }

  void _updateUndoSkipBanner(UndoSkipBanner? next) {
    final previous = _undoSkipBanner;
    _undoSkipBanner = next;
    if (next == null) {
      _undoExpiryTimer?.cancel();
      _undoExpiryTimer = null;
      return;
    }
    if (previous != null &&
        previous.expiresAt == next.expiresAt &&
        (_undoExpiryTimer?.isActive ?? false)) {
      return;
    }
    _undoExpiryTimer?.cancel();
    final remaining = next.expiresAt.difference(DateTime.now());
    final delay = remaining.isNegative ? Duration.zero : remaining;
    _undoExpiryTimer = Timer(delay, () {
      _undoExpiryTimer = null;
      if (_isDisposing || !mounted) return;
      final now = DateTime.now();
      if (_crossEpisodeUndo != null &&
          (_crossEpisodeUndo!.banner == next ||
              !now.isBefore(_crossEpisodeUndo!.banner.expiresAt))) {
        _crossEpisodeUndo = null;
      }
      _skipPromptEngine.expireUndoBanner(next);
      if (_undoSkipBanner == next ||
          (_undoSkipBanner != null &&
              !now.isBefore(_undoSkipBanner!.expiresAt))) {
        setState(() {
          _undoSkipBanner = null;
        });
      }
    });
  }

  void _evaluateSkipTick({
    required Duration position,
    required Duration duration,
  }) {
    if (_isDisposing ||
        !mounted ||
        _isOpeningCandidate ||
        _isSwitchingCandidate ||
        _pendingUndoRestore != null) {
      return;
    }
    final now = DateTime.now();
    if (_crossEpisodeUndo != null &&
        !now.isBefore(_crossEpisodeUndo!.banner.expiresAt)) {
      _crossEpisodeUndo = null;
    }
    final args = _skipProviderArgs;
    final plan = ref.read(
      episodeSkipControllerProvider(
        subjectId: args.subjectId,
        episodeNumber: args.episodeNumber,
      ),
    );
    final prefs =
        ref.read(playbackPreferencesStorageProvider).value ?? _playbackPrefs;
    if (prefs != null) {
      _playbackPrefs = prefs;
    }
    final hasNextEpisode = _adjacentEpisode(offset: 1) != null;
    final outcome = _skipPromptEngine.onPositionTick(
      position: position,
      duration: duration,
      plan: plan,
      autoSkipOp: !_isMiniPlayer && (prefs?.autoSkipOp ?? false),
      autoSkipEd: !_isMiniPlayer && (prefs?.autoSkipEd ?? false),
      autoPlayNext: prefs?.autoPlayNext ?? true,
      hasNextEpisode: hasNextEpisode,
      isCasting: _isCasting,
      controlsVisible: _controlsVisible,
    );
    final command = outcome.immediateCommand;
    if (command != null) {
      if (command.type == SkipActionType.nextEpisode &&
          outcome.undoBanner != null &&
          hasNextEpisode) {
        _crossEpisodeUndo = (
          originEpisode: _currentEpisode,
          banner: outcome.undoBanner!,
        );
        _executeSkipAction(command, preserveCrossEpisodeUndo: true);
      } else {
        if (outcome.undoBanner != null) {
          _crossEpisodeUndo = null;
        }
        _executeSkipAction(command);
      }
    }
    final effectiveUndoBanner = outcome.undoBanner ?? _crossEpisodeUndo?.banner;
    if (_activeSkipPrompt != outcome.prompt ||
        _undoSkipBanner != effectiveUndoBanner) {
      setState(() {
        _activeSkipPrompt = outcome.prompt;
        _updateUndoSkipBanner(effectiveUndoBanner);
      });
    }
  }

  void _checkAutoMarkForProgress(int positionMs, int durationMs) {
    if (_isDisposing || !mounted) return;
    if (durationMs < _minAutoMarkDuration.inMilliseconds) return;
    final thresholdMs = (durationMs * 0.85).round();
    if (positionMs < thresholdMs) return;
    unawaited(_maybeAutoMarkWatched());
  }

  Future<void> _maybeAutoMarkWatched() async {
    if (_isDisposing || !mounted) return;
    final episodeSnapshot = _currentEpisode;
    final keySnapshot = _positionKey;
    final prefs = _playbackPrefs ?? await _playbackPreferencesFuture;
    if (_isDisposing || !mounted || !prefs.autoMarkWatched) return;
    if (_positionKey != keySnapshot) return;

    final bangumiEpisodeId = _resolveBangumiEpisodeId(episodeSnapshot);
    if (bangumiEpisodeId == null) return;
    final dedupeKey = '$keySnapshot::$bangumiEpisodeId';
    if (!_autoMarkedEpisodeKeys.add(dedupeKey)) return;

    await ref
        .read(
          subjectEpisodeProgressControllerProvider(widget.subjectId).notifier,
        )
        .markWatchedAuto(bangumiEpisodeId);
  }

  Future<void> _savePosition() async {
    final episodeSnapshot = _currentEpisode;
    final keySnapshot = _positionKey;
    Duration position = _player.state.position;
    Duration duration = _player.state.duration;
    if (_isCasting && !_isDisposing && mounted) {
      final castState = ref.read(castControllerProvider);
      if (castState.positionMs > 0) {
        position = Duration(milliseconds: castState.positionMs);
      }
      if (castState.durationMs > 0) {
        duration = Duration(milliseconds: castState.durationMs);
      }
    }
    if (position >= _minResumePosition) {
      final storage = await _storageFuture;
      await storage.setPosition(keySnapshot, position.inMilliseconds);
    }
    await _syncEpisodeHistory(
      episode: episodeSnapshot,
      positionMs: position.inMilliseconds,
      durationMs: duration.inMilliseconds,
    );
  }

  Future<void> _clearSavedPosition() async {
    final keySnapshot = _positionKey;
    final storage = await _storageFuture;
    await storage.clearPosition(keySnapshot);
  }

  Future<void> _maybeResumePosition() async {
    final storage = await _storageFuture;
    final savedMs = storage.getPosition(_positionKey);
    if (savedMs == null) return;
    final target = Duration(milliseconds: savedMs);
    _skipPromptEngine.onUserSeek(target);
    await _player.seek(target);
  }

  void _handleVerticalDragStart(DragStartDetails details) {
    _dragStartX = details.globalPosition.dx;
  }

  void _handleVerticalDragUpdate(DragUpdateDetails details) {
    final startX = _dragStartX;
    if (startX == null) return;
    final size = MediaQuery.sizeOf(context);
    final delta = -details.delta.dy / size.height;
    if (startX < size.width / 2) {
      if (isDesktopPlatform()) return;
      unawaited(_adjustBrightness(delta));
    } else {
      unawaited(_adjustVolume(delta));
    }
  }

  Future<void> _setVolume(double value, {required bool showHud}) async {
    final clamped = value.clamp(0.0, 1.0);
    final muted = clamped <= 0.001;
    if (!muted) {
      _preMuteVolume = clamped;
    }
    if (mounted) {
      setState(() {
        _volume = clamped;
        _isMuted = muted;
        if (showHud) {
          _showVolumeHud = true;
          _showBrightnessHud = false;
        }
      });
    }
    if (showHud) {
      _scheduleHideHud();
    }
    await _player.setVolume(clamped * 100.0);
    try {
      await FlutterVolumeController.setVolume(clamped);
    } on Object {
      // Best-effort sync with system volume when plugin is available.
    }
  }

  Future<void> _adjustVolume(double delta) async {
    await _setVolume(_volume + delta, showHud: true);
  }

  Future<void> _toggleMute() async {
    if (_isMuted || _volume <= 0.001) {
      final restored = _preMuteVolume > 0.001 ? _preMuteVolume : 1.0;
      await _setVolume(restored, showHud: false);
    } else {
      _preMuteVolume = _volume;
      await _setVolume(0.0, showHud: false);
    }
  }

  Future<void> _adjustBrightness(double delta) async {
    final brightness = (_brightness + delta).clamp(0.0, 1.0);
    setState(() {
      _brightness = brightness;
      _showBrightnessHud = true;
      _showVolumeHud = false;
    });
    _scheduleHideHud();
    try {
      await ScreenBrightness().setApplicationScreenBrightness(brightness);
    } on Object {
      // Ignore MissingPluginException in tests.
    }
  }

  void _scheduleHideHud() {
    _hudHideTimer?.cancel();
    _hudHideTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) {
        setState(() {
          _showVolumeHud = false;
          _showBrightnessHud = false;
        });
      }
    });
  }

  // --- Horizontal drag seek preview ---

  void _handleHorizontalDragStart(DragStartDetails details) {
    _seekDragStartPosition = _player.state.position;
    _seekDragDeltaPx = 0.0;
    setState(() => _seekPreviewPosition = _seekDragStartPosition);
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;
    _seekDragDeltaPx += details.delta.dx;
    final offsetMs = ((_seekDragDeltaPx / width) * 180000).round();
    final rawTargetMs = _seekDragStartPosition.inMilliseconds + offsetMs;
    final durationMs = _player.state.duration.inMilliseconds;
    final clampedMs = durationMs > 0
        ? rawTargetMs.clamp(0, durationMs)
        : (rawTargetMs < 0 ? 0 : rawTargetMs);
    setState(() {
      _seekPreviewPosition = Duration(milliseconds: clampedMs);
    });
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    final target = _seekPreviewPosition;
    setState(() => _seekPreviewPosition = null);
    if (target != null) {
      _skipPromptEngine.onUserSeek(target);
      unawaited(_player.seek(target));
    }
  }

  void _handleHorizontalDragCancel() {
    if (_seekPreviewPosition != null) {
      setState(() => _seekPreviewPosition = null);
    }
  }

  // --- Double-tap & 3.0x temporary fast-forward ---

  void _handleDoubleTapDown(TapDownDetails details) {
    _lastDoubleTapLocalPosition = details.localPosition;
  }

  void _handleDoubleTap() {
    if (_controlsVisible) _scheduleHideControls();
    if (isDesktopPlatform()) {
      unawaited(_toggleFullscreen());
      return;
    }
    final width = MediaQuery.sizeOf(context).width;
    final dx = _lastDoubleTapLocalPosition?.dx ?? (width / 2);
    if (dx < width / 3) {
      unawaited(_seekBy(const Duration(seconds: -10)));
    } else if (dx > width * 2 / 3) {
      unawaited(_seekBy(const Duration(seconds: 10)));
    } else {
      _togglePlayPause();
    }
  }

  void _startTemporaryFastForward() {
    if (_isTempFastForward || _isCasting) return;
    _speedBeforeFastForward = _currentSpeed;
    setState(() => _isTempFastForward = true);
    unawaited(_player.setRate(_temporaryFastForwardRate));
  }

  void _stopTemporaryFastForward() {
    if (!_isTempFastForward) return;
    final restored = _speedBeforeFastForward ?? _currentSpeed;
    _speedBeforeFastForward = null;
    if (mounted) {
      setState(() => _isTempFastForward = false);
    } else {
      _isTempFastForward = false;
    }
    unawaited(_player.setRate(restored));
  }

  // --- Mouse hover wake & auto-hide ---

  void _handleMouseHover(PointerHoverEvent event) {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHideControls();
  }

  // --- Aspect ratio & Skip intro ---

  void _cycleVideoFit() {
    final nextIndex =
        (_videoFitCycle.indexOf(_videoFit) + 1) % _videoFitCycle.length;
    setState(() => _videoFit = _videoFitCycle[nextIndex]);
    if (_controlsVisible) _scheduleHideControls();
  }

  Future<void> _skipIntro() async {
    if (_isDisposing || !mounted) return;
    final castState = _isCasting ? ref.read(castControllerProvider) : null;
    final position = _isCasting && (castState?.positionMs ?? 0) > 0
        ? Duration(milliseconds: castState!.positionMs)
        : _player.state.position;
    final duration = _isCasting && (castState?.durationMs ?? 0) > 0
        ? Duration(milliseconds: castState!.durationMs)
        : _player.state.duration;

    final args = _skipProviderArgs;
    var plan = ref.read(
      episodeSkipControllerProvider(
        subjectId: args.subjectId,
        episodeNumber: args.episodeNumber,
      ),
    );
    if (plan.opening == null && duration > Duration.zero) {
      await _refreshMpvSkipChapters(duration);
      if (_isDisposing || !mounted) return;
      plan = ref.read(
        episodeSkipControllerProvider(
          subjectId: args.subjectId,
          episodeNumber: args.episodeNumber,
        ),
      );
    }

    Duration target;
    final op = plan.opening;
    if (op != null && position < op.end) {
      target = op.end;
    } else {
      target = position + Duration(seconds: plan.fallbackOpSpanSec);
      if (duration > Duration.zero && target > duration) {
        target = duration;
      }
      if (target.isNegative) {
        target = Duration.zero;
      }
    }

    _skipPromptEngine.onUserSeek(target);
    if (_isCasting) {
      await ref
          .read(castControllerProvider.notifier)
          .seek(target.inMilliseconds);
    } else {
      await _player.seek(target);
    }
  }

  // --- Prev / Next episode switching ---

  MergedEpisode? _adjacentEpisode({required int offset}) {
    final episodes = _mergedEpisodes;
    if (episodes == null) return null;
    final sameSource = episodes
        .where((e) => e.sourceId == _currentEpisode.sourceId)
        .toList();
    final currentIndex = sameSource.indexWhere(
      (e) => e.title == _currentEpisode.title,
    );
    if (currentIndex == -1) return null;
    final targetIndex = currentIndex + offset;
    if (targetIndex < 0 || targetIndex >= sameSource.length) return null;
    return sameSource[targetIndex];
  }

  void _switchToEpisode(
    MergedEpisode next, {
    bool closeDrawer = false,
    bool preserveCrossEpisodeUndo = false,
    Duration? resumePositionOverride,
    SkipSegment? initialDismissedSegment,
  }) {
    if (next.sourceId == _currentEpisode.sourceId &&
        next.title == _currentEpisode.title) {
      if (closeDrawer && _drawerOpen) {
        setState(() => _drawerOpen = false);
      }
      return;
    }
    final wasCastCompleted = _castCompletionHandled;
    _castCompletionHandled = false;
    if (!wasCastCompleted) {
      unawaited(_savePosition());
    }
    _btStatsTimer?.cancel();
    _btStatsTimer = null;
    _btStats = null;
    _cachedProxyUrls.clear();
    _pendingProxyRegistrations.clear();
    _lanProxyUnavailable = false;
    _candidates = null;
    _lastPreparedCastUrl = null;
    if (!_isCasting && Platform.isMacOS) {
      unawaited(_castChannel.clearPreparedCast().catchError((_) {}));
    }
    if (!preserveCrossEpisodeUndo) {
      _crossEpisodeUndo = null;
      _undoExpiryTimer?.cancel();
      _undoExpiryTimer = null;
    }
    if (resumePositionOverride != null && initialDismissedSegment != null) {
      _pendingUndoRestore = (
        positionKey: '${widget.subjectId}::${next.sourceId}::${next.title}',
        targetPosition: resumePositionOverride,
        dismissedSegmentId: initialDismissedSegment.id,
      );
    } else {
      _pendingUndoRestore = null;
    }
    _openCandidateGeneration++;
    _isOpeningCandidate = false;
    _skipPromptEngine.reset();
    if (initialDismissedSegment != null) {
      _skipPromptEngine.dismiss(initialDismissedSegment.id);
    }
    if (resumePositionOverride != null) {
      _skipPromptEngine.onUserSeek(resumePositionOverride);
    }
    setState(() {
      _currentEpisode = next;
      _hasAdvancedToNextEpisode = true;
      _subDelaySeconds = 0.0;
      _activeSkipPrompt = null;
      _updateUndoSkipBanner(
        preserveCrossEpisodeUndo ? _crossEpisodeUndo?.banner : null,
      );
      if (closeDrawer) _drawerOpen = false;
    });
    _pushNowPlayingMetadata(force: true);
    unawaited(_syncEpisodeHistory(episode: next, positionMs: 0, durationMs: 0));
  }

  void _playPreviousEpisode() {
    final prev = _adjacentEpisode(offset: -1);
    if (prev != null) _switchToEpisode(prev);
  }

  void _playNextEpisode() {
    final next = _adjacentEpisode(offset: 1);
    if (next != null) _switchToEpisode(next);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      if (_isCasting) {
        _rightArrowHoldTimer?.cancel();
        _rightArrowFastForwardActive = false;
        if (event is KeyDownEvent) {
          unawaited(_seekBy(const Duration(seconds: 10)));
        }
        return KeyEventResult.handled;
      }
      if (event is KeyDownEvent) {
        _rightArrowFastForwardActive = false;
        _rightArrowHoldTimer?.cancel();
        _rightArrowHoldTimer = Timer(const Duration(milliseconds: 250), () {
          _rightArrowFastForwardActive = true;
          _startTemporaryFastForward();
        });
        return KeyEventResult.handled;
      }
      if (event is KeyRepeatEvent) {
        _rightArrowHoldTimer?.cancel();
        if (!_rightArrowFastForwardActive) {
          _rightArrowFastForwardActive = true;
          _startTemporaryFastForward();
        }
        return KeyEventResult.handled;
      }
      if (event is KeyUpEvent) {
        final wasHolding = _rightArrowFastForwardActive;
        _rightArrowHoldTimer?.cancel();
        _rightArrowFastForwardActive = false;
        if (wasHolding) {
          _stopTemporaryFastForward();
        } else {
          unawaited(_seekBy(const Duration(seconds: 10)));
        }
        return KeyEventResult.handled;
      }
    }

    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        _togglePlayPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        unawaited(_seekBy(const Duration(seconds: -10)));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        unawaited(_adjustVolume(0.05));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        unawaited(_adjustVolume(-0.05));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.bracketLeft:
        _playPreviousEpisode();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.bracketRight:
        _playNextEpisode();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyS:
        final prompt = _activeSkipPrompt;
        if (prompt != null) {
          _skipPromptEngine.dismiss(prompt.segment.id);
          setState(() => _activeSkipPrompt = null);
          _executeSkipAction(prompt.action);
        } else {
          unawaited(_skipIntro());
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyM:
        unawaited(_toggleMute());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyF:
        unawaited(_toggleFullscreen());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyP:
        if (_desktopWindowChannel.isSupported && !_isCasting) {
          unawaited(_toggleMiniPlayer());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      case LogicalKeyboardKey.keyE:
        _toggleDrawer();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        if (_drawerOpen) {
          setState(() => _drawerOpen = false);
          return KeyEventResult.handled;
        }
        if (_isMiniPlayer) {
          unawaited(_exitMiniPlayerIfNeeded());
          return KeyEventResult.handled;
        }
        if (_isFullscreen) {
          unawaited(_toggleFullscreen());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
  }

  Future<void> _seekBy(Duration delta) async {
    if (_isCasting) {
      final castState = ref.read(castControllerProvider);
      final basePosition = castState.positionMs > 0
          ? Duration(milliseconds: castState.positionMs)
          : _player.state.position;
      final rawTarget = basePosition + delta;
      final nonNegative = rawTarget.isNegative ? Duration.zero : rawTarget;
      final maxDuration = castState.durationMs > 0
          ? Duration(milliseconds: castState.durationMs)
          : null;
      final clamped = (maxDuration != null && nonNegative > maxDuration)
          ? maxDuration
          : nonNegative;
      _skipPromptEngine.onUserSeek(clamped);
      await ref
          .read(castControllerProvider.notifier)
          .seek(clamped.inMilliseconds);
      return;
    }
    final target = _player.state.position + delta;
    final clamped = target.isNegative ? Duration.zero : target;
    _skipPromptEngine.onUserSeek(clamped);
    await _player.seek(clamped);
  }

  Future<void> _toggleFullscreen() async {
    if (!mounted) return;
    if (!_isFullscreen && _isMiniPlayer) {
      await _exitMiniPlayerIfNeeded();
      if (!mounted) return;
    }
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    try {
      if (!isDesktopPlatform()) {
        if (next) {
          unawaited(
            SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
          );
          unawaited(
            SystemChrome.setPreferredOrientations(const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]),
          );
        } else {
          unawaited(
            SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
          );
          unawaited(SystemChrome.setPreferredOrientations(const []));
        }
      }
      if (widget.debugFullscreenCallback != null) {
        await widget.debugFullscreenCallback!(next);
      } else if (isDesktopPlatform()) {
        if (next) {
          await defaultEnterNativeFullscreen();
        } else {
          await defaultExitNativeFullscreen();
        }
      }
    } on Object {
      // Ignore native window errors in headless test environments.
    }
  }

  Future<void> _toggleMiniPlayer() async {
    if (!mounted || !_desktopWindowChannel.isSupported) return;
    if (_isMiniPlayer) {
      await _exitMiniPlayerIfNeeded();
      return;
    }
    if (_isCasting) return;
    if (_drawerOpen) {
      setState(() => _drawerOpen = false);
    }
    if (_isFullscreen) {
      await _toggleFullscreen();
      if (!mounted) return;
    }
    setState(() => _isMiniPlayer = true);
    unawaited(_castChannel.setButtonVisible(false).catchError((_) {}));
    try {
      await _desktopWindowChannel.enterMiniPlayer();
    } on Object {
      // Ignore native window errors in headless test environments.
    }
  }

  Future<void> _exitMiniPlayerIfNeeded() async {
    if (!_isMiniPlayer) return;
    if (mounted) {
      setState(() => _isMiniPlayer = false);
      _scheduleHideControls();
    } else {
      _isMiniPlayer = false;
    }
    try {
      await _desktopWindowChannel.exitMiniPlayer();
    } on Object {
      // Ignore native window errors in headless test environments.
    }
  }

  Future<void> _closePlayerFromMiniPlayer() async {
    await _exitMiniPlayerIfNeeded();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  void _toggleDrawer() {
    setState(() => _drawerOpen = !_drawerOpen);
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || _isDisposing) return;
      final castState = ref.read(castControllerProvider);
      if (castState.isRoutePickerOpen ||
          castState.status == CastStatus.casting) {
        return;
      }
      setState(() => _controlsVisible = false);
    });
  }

  void _showUnsupportedCastHint() {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('当前片源不支持直接投屏，请在选集面板切换至稀饭 / AGE / OmoFun 片源'),
          action: SnackBarAction(
            label: '切换片源',
            onPressed: () {
              if (!mounted) return;
              setState(() => _drawerOpen = true);
            },
          ),
        ),
      );
  }

  Future<void> _openCastSheet() async {
    _hideControlsTimer?.cancel();
    setState(() => _modalSheetOpen = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: const Color(0xFF1C1C1E),
        builder: (sheetContext) => CastDeviceSheet(
          onSelectDlnaDevice: (device) {
            Navigator.of(sheetContext).pop();
            unawaited(_handleSelectDlnaDevice(device));
          },
          onDisconnect: () {
            Navigator.of(sheetContext).pop();
            unawaited(_disconnectCast());
          },
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _modalSheetOpen = false);
        _scheduleHideControls();
      }
    }
  }

  Future<void> _handleSelectDlnaDevice(DlnaDevice device) async {
    final candidates = _candidates;
    if (candidates == null || candidates.isEmpty) return;
    try {
      final target =
          selectCastableSource(
            candidates,
            preferredIndex: _candidateIndex,
            lanProxyAvailable: !_lanProxyUnavailable,
          ) ??
          candidates[_candidateIndex];
      final resolved = await _resolveCastTarget(
        target,
        allowPrepareTorrent: true,
      );
      if (resolved == null) {
        throw StateError('无法建立局域网投屏代理，请检查设备是否连接至同一局域网');
      }
      if (!mounted || _isDisposing) return;
      final currentCast = ref.read(castControllerProvider);
      final initialPositionMs = currentCast.status == CastStatus.casting
          ? currentCast.positionMs
          : _player.state.position.inMilliseconds;
      _suppressDuplicateCastFailedSnackBar = true;
      await ref
          .read(castControllerProvider.notifier)
          .startDlnaCast(
            device: device,
            url: resolved.url,
            title: _headerTitle(),
            positionMs: initialPositionMs,
          );
      _suppressDuplicateCastFailedSnackBar = false;
    } catch (e) {
      scheduleMicrotask(() {
        _suppressDuplicateCastFailedSnackBar = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('投屏启动失败：$e')));
    }
  }

  Future<void> _disconnectCast() async {
    await ref.read(castControllerProvider.notifier).stop();
  }

  void _toggleControls() {
    if (_drawerOpen) {
      setState(() => _drawerOpen = false);
      return;
    }
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _scheduleHideControls();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  Future<void> _takeScreenshot() async {
    final bytes = await _player.screenshot(format: 'image/png');
    if (bytes == null || !mounted) return;
    if (isDesktopPlatform()) {
      Directory? targetDir;
      try {
        targetDir = await (widget.debugDownloadsDirectoryProvider != null
            ? widget.debugDownloadsDirectoryProvider!()
            : getDownloadsDirectory());
      } on Object {
        targetDir = null;
      }
      if (targetDir == null) {
        try {
          targetDir = await getApplicationDocumentsDirectory();
        } on Object {
          targetDir = null;
        }
      }
      if (targetDir == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('截图保存失败：无法访问保存目录')));
        }
        return;
      }
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      final fileName =
          'AniMeow_Screenshot_${DateTime.now().millisecondsSinceEpoch}.png';
      final file = File(p.join(targetDir.path, fileName));
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      _triggerScreenshotFlash();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('截图已保存：${file.path}')));
      return;
    }

    final result = await SaverGallery.saveImage(
      bytes,
      fileName: 'animeko_${DateTime.now().millisecondsSinceEpoch}.png',
      skipIfExists: false,
    );
    if (!mounted) return;
    if (result.isSuccess) {
      _triggerScreenshotFlash();
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('截图保存失败：${result.errorMessage}')));
    }
  }

  void _triggerScreenshotFlash() {
    _screenshotFlashTimer?.cancel();
    setState(() => _screenshotFlash = true);
    _screenshotFlashTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _screenshotFlash = false);
    });
  }

  Future<void> _maybePlayNextEpisode() async {
    if (_hasAdvancedToNextEpisode || !mounted) return;
    final prefs = _playbackPrefs ?? await _playbackPreferencesFuture;
    if (!mounted || _hasAdvancedToNextEpisode || !prefs.autoPlayNext) return;
    final next = _adjacentEpisode(offset: 1);
    if (next == null) return;
    _switchToEpisode(next);
  }

  @override
  void dispose() {
    _isDisposing = true;
    unawaited(_completedSubscription?.cancel());
    unawaited(_bufferingSubscription?.cancel());
    unawaited(_errorSubscription?.cancel());
    unawaited(_playingSubscription?.cancel());
    unawaited(_positionSubscription?.cancel());
    unawaited(_durationSubscription?.cancel());
    unawaited(_rateSubscription?.cancel());
    unawaited(_nowPlayingSubscription?.cancel());
    _savePositionTimer?.cancel();
    _nowPlayingCooldownTimer?.cancel();
    _hideControlsTimer?.cancel();
    _bufferTimeoutTimer?.cancel();
    _btStatsTimer?.cancel();
    _rightArrowHoldTimer?.cancel();
    unawaited(_savePosition());
    _hudHideTimer?.cancel();
    _screenshotFlashTimer?.cancel();
    _undoExpiryTimer?.cancel();
    unawaited(_wakelockService.disable());
    unawaited(_safeSetSystemVolumeUi(true));
    unawaited(_desktopWindowChannel.exitMiniPlayer().catchError((_) {}));
    unawaited(_nowPlayingChannel.clear().catchError((_) {}));
    if (!isDesktopPlatform()) {
      unawaited(
        ScreenBrightness().resetApplicationScreenBrightness().catchError(
          (_) {},
        ),
      );
      if (_isFullscreen) {
        unawaited(
          SystemChrome.setEnabledSystemUIMode(
            SystemUiMode.edgeToEdge,
          ).catchError((_) {}),
        );
        unawaited(
          SystemChrome.setPreferredOrientations(const []).catchError((_) {}),
        );
      }
    }
    if (_isFullscreen) {
      if (widget.debugFullscreenCallback != null) {
        unawaited(widget.debugFullscreenCallback!(false));
      } else if (isDesktopPlatform()) {
        unawaited(defaultExitNativeFullscreen().catchError((_) {}));
      }
    }
    unawaited(_castChannel.setButtonVisible(false).catchError((_) {}));
    if (!_isCasting && Platform.isMacOS) {
      unawaited(_castChannel.clearPreparedCast().catchError((_) {}));
    }
    unawaited(_disposePlayer());
    super.dispose();
  }

  Future<void> _disposePlayer() async {
    await _player.stop();
    if (widget.debugPlayer == null) {
      await _player.dispose();
    }
  }

  void _retry() {
    _openCandidateGeneration++;
    _isOpeningCandidate = false;
    _castCompletionHandled = false;
    _crossEpisodeUndo = null;
    _pendingUndoRestore = null;
    _undoExpiryTimer?.cancel();
    _undoExpiryTimer = null;
    _skipPromptEngine.reset();
    setState(() {
      _playbackError = null;
      _activeSkipPrompt = null;
      _updateUndoSkipBanner(null);
    });
    _btStatsTimer?.cancel();
    _btStatsTimer = null;
    _btStats = null;
    _cachedProxyUrls.clear();
    _pendingProxyRegistrations.clear();
    _lanProxyUnavailable = false;
    final previousCandidates = _candidates;
    if (previousCandidates != null) {
      unawaited(previousCandidates[_candidateIndex].dispose());
    }
    _candidateIndex = 0;
    _candidates = null;
    _openingOrOpenedPositionKey = null;
    ref.invalidate(
      episodePlayControllerProvider(
        episode: _currentEpisode,
        subjectId: widget.subjectId,
      ),
    );
  }

  bool _isActiveBtSwarm(TorrentLiveStats stats) {
    return !stats.finished &&
        (stats.downloadSpeedBytesPerSec > 0 ||
            stats.livePeers > 0 ||
            stats.connectingPeers > 0);
  }

  void _startBtStatsPolling(MediaPlaybackSource source) {
    _btStatsTimer?.cancel();
    _btStatsTimer = null;
    if (source is! TorrentPlaybackSource) {
      if (_btStats != null && mounted) {
        setState(() => _btStats = null);
      } else {
        _btStats = null;
      }
      return;
    }
    final torrentId = source.torrentId;
    if (torrentId == null) return;

    Future<void> pollOnce() async {
      if (_isDisposing || !mounted) return;
      try {
        final stats = await ref
            .read(rqbitEngineProvider)
            .getTorrentStats(torrentId);
        if (_isDisposing || !mounted) return;
        if (stats != null) {
          setState(() => _btStats = stats);
          if (_isBuffering && _isActiveBtSwarm(stats)) {
            _bufferTimeoutTimer?.cancel();
            _bufferTimeoutTimer = Timer(
              const Duration(seconds: 30),
              _handleBufferTimeout,
            );
          }
        }
      } on Object {
        // Ignore transient rqbit stats failures.
      }
    }

    unawaited(pollOnce());
    _btStatsTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(pollOnce()),
    );
  }

  Future<({String url, Map<String, String> headers})?> _resolveCastTarget(
    MediaPlaybackSource source, {
    required bool allowPrepareTorrent,
  }) async {
    if (isDirectCastable(source)) {
      final playableUrl = await source.prepare();
      return (url: playableUrl, headers: source.headers);
    }
    if (isLanProxyCastable(source)) {
      final cached = _cachedProxyUrls[source];
      if (cached != null) {
        return (url: cached, headers: const <String, String>{});
      }
      if (source is TorrentPlaybackSource && source.torrentId == null) {
        if (!allowPrepareTorrent) return null;
        await source.prepare();
      } else {
        await source.prepare();
      }
      final cachedAfterPrepare = _cachedProxyUrls[source];
      if (cachedAfterPrepare != null) {
        return (url: cachedAfterPrepare, headers: const <String, String>{});
      }
      final pending = _pendingProxyRegistrations[source] ??= _lanCastProxyServer
          .registerSource(source);
      String? proxyUrl;
      try {
        proxyUrl = await pending;
      } finally {
        _pendingProxyRegistrations.remove(source);
      }
      if (proxyUrl == null) {
        if (mounted && !_lanProxyUnavailable) {
          setState(() => _lanProxyUnavailable = true);
        }
        return null;
      }
      if (_lanProxyUnavailable && mounted) {
        setState(() => _lanProxyUnavailable = false);
      } else {
        _lanProxyUnavailable = false;
      }
      _cachedProxyUrls[source] = proxyUrl;
      return (url: proxyUrl, headers: const <String, String>{});
    }
    if (!allowPrepareTorrent) return null;
    final playableUrl = await source.prepare();
    return (url: playableUrl, headers: source.headers);
  }

  Future<void> _handleResolvedCandidates(
    String targetPositionKey,
    List<MediaPlaybackSource> candidates,
  ) async {
    if (!mounted || _positionKey != targetPositionKey) return;
    _openingOrOpenedPositionKey = targetPositionKey;
    _candidates = candidates;
    _candidateIndex = 0;
    setState(() => _playbackError = null);
    unawaited(_syncPreparedCastCandidate());
    try {
      await _openCandidate(candidates[_candidateIndex]);
      if (mounted &&
          ref.read(castControllerProvider).status == CastStatus.casting) {
        final target =
            selectCastableSource(
              candidates,
              preferredIndex: _candidateIndex,
              lanProxyAvailable: !_lanProxyUnavailable,
            ) ??
            candidates[_candidateIndex];
        setState(() {
          _isCasting = true;
          _castIsPlaying = true;
        });
        _syncWakelock(isPlaying: false);
        unawaited(_startCastingOnActiveBackend(target, initialPositionMs: 0));
        unawaited(_player.pause());
      }
    } catch (e) {
      if (mounted) setState(() => _playbackError = e.toString());
    }
  }

  /// Pre-stages a muted, paused `AVPlayerItem` on the native AirPlay engine as
  /// soon as a castable candidate is available. macOS's `AVPlayer` only binds
  /// an active `FigPlayer` / `AVOutputContext` when `currentItem != nil`, so
  /// pre-staging breaks the chicken-and-egg deadlock where `AVRoutePickerView`
  /// could never flip `isExternalPlaybackActive` on an itemless player.
  Future<void> _syncPreparedCastCandidate() async {
    if (!Platform.isMacOS || _isDisposing || !mounted || _isCasting) return;
    final candidates = _candidates;
    final castable = candidates == null
        ? null
        : selectCastableSource(
            candidates,
            preferredIndex: _candidateIndex,
            lanProxyAvailable: !_lanProxyUnavailable,
          );
    if (castable == null) {
      if (_lastPreparedCastUrl != null) {
        _lastPreparedCastUrl = null;
        try {
          await _castChannel.clearPreparedCast();
        } on Object {
          // Best-effort in headless tests or unsupported platforms.
        }
      }
      return;
    }
    try {
      final resolved = await _resolveCastTarget(
        castable,
        allowPrepareTorrent: false,
      );
      if (resolved == null) {
        if (_lastPreparedCastUrl != null) {
          _lastPreparedCastUrl = null;
          await _castChannel.clearPreparedCast();
        }
        return;
      }
      if (_isDisposing || !mounted || _isCasting) return;
      if (_lastPreparedCastUrl == resolved.url) return;
      _lastPreparedCastUrl = resolved.url;
      await _castChannel.prepareCast(
        url: resolved.url,
        headers: resolved.headers,
      );
    } on Object {
      // Never fail local playback if AirPlay pre-staging fails.
    }
  }

  Future<void> _openCandidate(MediaPlaybackSource source) async {
    _castCompletionHandled = false;
    if (mounted) setState(() => _isBuffering = true);
    final playableUrl = await source.prepare();
    _startBtStatsPolling(source);
    unawaited(_syncPreparedCastCandidate());
    await _configureProxy(source, playableUrl);
    await _configureDemuxerOptions(source);
    final openGen = ++_openCandidateGeneration;
    _isOpeningCandidate = true;
    try {
      await _player.open(
        Media(playableUrl, httpHeaders: source.headers),
        play: !_isCasting,
      );
      unawaited(_refreshMpvSkipChapters(_player.state.duration));
      final prefs = _playbackPrefs ?? await _playbackPreferencesFuture;
      _playbackPrefs = prefs;
      if (!_initialSpeedLoaded) {
        _currentSpeed = prefs.defaultSpeed;
        _initialSpeedLoaded = true;
        if (mounted) setState(() {});
      }
      if (!_playbackStylesLoaded) {
        _subtitleStyle = prefs.getSubtitleStyle();
        _anime4kPreset = prefs.getAnime4kPreset();
        _playbackStylesLoaded = true;
        if (mounted) setState(() {});
      }
      await _applyMpvVisualPreferences();
      final activeRate = _isTempFastForward
          ? _temporaryFastForwardRate
          : _currentSpeed;
      await _player.setRate(activeRate);
      if (_openCandidateGeneration != openGen || _isDisposing || !mounted) {
        return;
      }
      final pendingRestore = _pendingUndoRestore;
      if (pendingRestore != null &&
          pendingRestore.positionKey == _positionKey) {
        _pendingUndoRestore = null;
        _skipPromptEngine.dismiss(pendingRestore.dismissedSegmentId);
        _skipPromptEngine.onUserSeek(pendingRestore.targetPosition);
        if (_isCasting) {
          await ref
              .read(castControllerProvider.notifier)
              .seek(pendingRestore.targetPosition.inMilliseconds);
        } else {
          await _player.seek(pendingRestore.targetPosition);
        }
      } else if (!_isSwitchingCandidate) {
        await _maybeResumePosition();
      }
    } finally {
      if (_openCandidateGeneration == openGen) {
        _isOpeningCandidate = false;
      }
    }
    if (_openCandidateGeneration != openGen || _isDisposing || !mounted) return;
    await _syncEpisodeHistory(episode: _currentEpisode);
    _pushNowPlayingMetadata(force: true);
    if (mounted) _hasAdvancedToNextEpisode = false;
  }

  Future<void> _startCastingOnActiveBackend(
    MediaPlaybackSource source, {
    required int initialPositionMs,
  }) async {
    _castCompletionHandled = false;
    try {
      final resolved = await _resolveCastTarget(
        source,
        allowPrepareTorrent: true,
      );
      if (resolved == null) {
        throw StateError('无法建立局域网投屏代理，请检查设备是否连接至同一局域网');
      }
      if (!mounted || _isDisposing) return;
      await ref
          .read(castControllerProvider.notifier)
          .startCastOnActiveBackend(
            url: resolved.url,
            headers: resolved.headers,
            title: _headerTitle(),
            positionMs: initialPositionMs < 0 ? 0 : initialPositionMs,
          );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('投屏失败：$e')));
      if (ref.read(castControllerProvider).status == CastStatus.casting) {
        unawaited(ref.read(castControllerProvider.notifier).stop());
      } else {
        unawaited(_player.play());
      }
    }
  }

  Future<void> _switchToCandidate(int newIndex) async {
    final candidates = _candidates;
    if (candidates == null ||
        newIndex == _candidateIndex ||
        _isSwitchingCandidate) {
      return;
    }
    _isSwitchingCandidate = true;
    try {
      final currentCast = ref.read(castControllerProvider);
      final capturedPosition =
          currentCast.status == CastStatus.casting && currentCast.positionMs > 0
          ? Duration(milliseconds: currentCast.positionMs)
          : _player.state.position;
      final previous = candidates[_candidateIndex];
      _btStatsTimer?.cancel();
      _btStatsTimer = null;
      _btStats = null;
      unawaited(previous.dispose());
      _candidateIndex = newIndex;
      unawaited(_syncPreparedCastCandidate());
      await _openCandidate(candidates[newIndex]);
      _skipPromptEngine.onUserSeek(capturedPosition);
      await _player.seek(capturedPosition);
      if (mounted &&
          ref.read(castControllerProvider).status == CastStatus.casting) {
        setState(() {
          _isCasting = true;
          _castIsPlaying = true;
        });
        _syncWakelock(isPlaying: false);
        unawaited(
          _startCastingOnActiveBackend(
            candidates[newIndex],
            initialPositionMs: capturedPosition.inMilliseconds,
          ),
        );
        unawaited(_player.pause());
      }
    } finally {
      _isSwitchingCandidate = false;
      if (mounted) setState(() {});
    }
  }

  void _showLineSwitchSheet() {
    final candidates = _candidates;
    if (candidates == null) return;
    _hideControlsTimer?.cancel();
    setState(() => _modalSheetOpen = true);
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => LineSwitchSheet(
        candidates: candidates,
        currentIndex: _candidateIndex,
        onSelect: (index) {
          Navigator.pop(sheetContext);
          _switchToCandidate(index).catchError((Object e) {
            if (mounted) setState(() => _playbackError = e.toString());
          });
        },
      ),
    ).whenComplete(() {
      if (mounted) {
        setState(() => _modalSheetOpen = false);
        _scheduleHideControls();
      }
    });
  }

  void _showTrackSwitchSheet() {
    _hideControlsTimer?.cancel();
    setState(() => _modalSheetOpen = true);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (_) => TrackSwitchSheet(
        player: _player,
        initialSubDelay: _subDelaySeconds,
        onSubDelayChanged: (next) => _subDelaySeconds = next,
        pickSubtitleFile: widget.debugSubtitleFilePicker,
        subtitleStyle: _subtitleStyle,
        onSubtitleStyleChanged: (next) =>
            unawaited(_handleSubtitleStyleChanged(next)),
        anime4kPreset: _anime4kPreset,
        onAnime4kPresetChanged: (next) =>
            unawaited(_handleAnime4kPresetChanged(next)),
      ),
    ).whenComplete(() {
      if (mounted) {
        setState(() => _modalSheetOpen = false);
        _scheduleHideControls();
      }
    });
  }

  void _showAnime4kSheet() {
    _hideControlsTimer?.cancel();
    setState(() => _modalSheetOpen = true);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Anime4K 实时超分画质',
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final preset in Anime4kPreset.values)
                ListTile(
                  key: Key('anime4k-sheet-option-${preset.name}'),
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  selected: preset == _anime4kPreset,
                  selectedTileColor: Colors.white.withValues(alpha: 0.08),
                  title: Text(
                    preset.label,
                    style: TextStyle(
                      color: preset == _anime4kPreset
                          ? Theme.of(sheetContext).colorScheme.primary
                          : Colors.white,
                      fontWeight: preset == _anime4kPreset
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                  subtitle: Text(
                    preset.description,
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                  trailing: preset == _anime4kPreset
                      ? Icon(
                          Icons.check_rounded,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_handleAnime4kPresetChanged(preset));
                  },
                ),
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      if (mounted) {
        setState(() => _modalSheetOpen = false);
        _scheduleHideControls();
      }
    });
  }

  void _handleBufferTimeout() {
    _bufferTimeoutTimer = null;
    if (!mounted) return;
    final candidates = _candidates;
    if (candidates == null) return;
    final currentCandidate = _candidateIndex < candidates.length
        ? candidates[_candidateIndex]
        : null;
    if (currentCandidate is TorrentPlaybackSource &&
        _btStats != null &&
        _isActiveBtSwarm(_btStats!)) {
      _bufferTimeoutTimer = Timer(
        const Duration(seconds: 30),
        _handleBufferTimeout,
      );
      return;
    }
    if (_candidateIndex + 1 < candidates.length) {
      final previousCandidate = candidates[_candidateIndex];
      _btStatsTimer?.cancel();
      _btStatsTimer = null;
      _btStats = null;
      _candidateIndex++;
      unawaited(previousCandidate.dispose());
      unawaited(_syncPreparedCastCandidate());
      _openCandidate(candidates[_candidateIndex]).catchError((Object e) {
        if (mounted) setState(() => _playbackError = e.toString());
      });
    } else {
      setState(() => _playbackError = '缓冲超时，未找到可用线路');
    }
  }

  Widget _buildDrawer() {
    return Positioned(
      top: 0,
      right: 0,
      bottom: 0,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: _drawerOpen ? 320 : 0,
        color: Colors.black87,
        child: _drawerOpen
            ? SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Builder(
                    builder: (context) {
                      final episodesAsync = ref.watch(
                        subjectEpisodesControllerProvider(
                          subjectId: widget.subjectId,
                          subjectName: widget.subjectName,
                        ),
                      );
                      final sources = ref.watch(mediaSourcesProvider);
                      return episodesAsync.when(
                        data: (episodes) => EpisodeSourceGrid(
                          episodes: episodes,
                          sources: sources,
                          currentEpisode: _currentEpisode,
                          initialSourceId: _currentEpisode.sourceId,
                          onEpisodeSelected: (episode) {
                            _switchToEpisode(episode, closeDrawer: true);
                          },
                        ),
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (error, stack) => Text(
                          '加载失败：$error',
                          style: const TextStyle(color: Colors.white),
                        ),
                      );
                    },
                  ),
                ),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentKey = _positionKey;
    final provider = episodePlayControllerProvider(
      episode: _currentEpisode,
      subjectId: widget.subjectId,
    );
    ref.listen(provider, (previous, next) {
      next.whenData((candidates) {
        unawaited(_handleResolvedCandidates(_positionKey, candidates));
      });
    });
    ref.listen(
      subjectMainEpisodesControllerProvider(subjectId: widget.subjectId),
      (previous, next) {
        next.whenData((episodes) {
          _bangumiEpisodes = episodes;
          unawaited(_syncEpisodeHistory(episode: _currentEpisode));
        });
      },
    );
    ref.listen(castControllerProvider, (previous, next) {
      _isCasting = next.status == CastStatus.casting;
      if (next.isRoutePickerOpen && !(previous?.isRoutePickerOpen ?? false)) {
        _hideControlsTimer?.cancel();
        if (mounted && !_controlsVisible) {
          setState(() => _controlsVisible = true);
        }
      } else if (!next.isRoutePickerOpen &&
          (previous?.isRoutePickerOpen ?? false) &&
          next.status != CastStatus.casting) {
        _scheduleHideControls();
      }

      if (next.status == CastStatus.casting &&
          (previous?.status != CastStatus.casting ||
              previous?.backend != next.backend)) {
        _castCompletionHandled = false;
        if (_isMiniPlayer) {
          unawaited(_exitMiniPlayerIfNeeded());
        }
        _rightArrowHoldTimer?.cancel();
        _rightArrowFastForwardActive = false;
        if (_isTempFastForward) {
          _stopTemporaryFastForward();
        }
        _hideControlsTimer?.cancel();
        _syncWakelock(isPlaying: false);
        unawaited(_player.pause());
        if (mounted) {
          setState(() {
            _controlsVisible = true;
            _castIsPlaying = next.isPlaying;
          });
        }
        if (next.backend == CastBackend.airPlay) {
          final candidates = _candidates;
          if (candidates == null || candidates.isEmpty) return;
          final target =
              selectCastableSource(
                candidates,
                preferredIndex: _candidateIndex,
                lanProxyAvailable: !_lanProxyUnavailable,
              ) ??
              candidates[_candidateIndex];
          final initialPositionMs = previous?.status == CastStatus.casting
              ? previous!.positionMs
              : _player.state.position.inMilliseconds;
          unawaited(
            _startCastingOnActiveBackend(
              target,
              initialPositionMs: initialPositionMs,
            ),
          );
        }
      } else if (next.status == CastStatus.casting) {
        if (mounted && _castIsPlaying != next.isPlaying) {
          setState(() => _castIsPlaying = next.isPlaying);
        }
        if (next.isPlaying &&
            next.durationMs > 0 &&
            next.positionMs < next.durationMs) {
          _castCompletionHandled = false;
        }
        _checkAutoMarkForProgress(next.positionMs, next.durationMs);
        if (next.durationMs > 0) {
          final castDuration = Duration(milliseconds: next.durationMs);
          final args = _skipProviderArgs;
          ref
              .read(
                episodeSkipControllerProvider(
                  subjectId: args.subjectId,
                  episodeNumber: args.episodeNumber,
                ).notifier,
              )
              .updateDuration(castDuration);
          _evaluateSkipTick(
            position: Duration(milliseconds: next.positionMs),
            duration: castDuration,
          );
        }
        if (!_castCompletionHandled &&
            next.durationMs > 0 &&
            next.positionMs >= next.durationMs &&
            !next.isPlaying) {
          _castCompletionHandled = true;
          unawaited(_clearSavedPosition());
          unawaited(_maybePlayNextEpisode());
        }
      } else if (previous?.status == CastStatus.casting &&
          next.status == CastStatus.idle) {
        _castCompletionHandled = false;
        _lastPreparedCastUrl = null;
        final resumeMs = next.lastKnownPositionMs;
        if (resumeMs != null && resumeMs > 0) {
          final resumeTarget = Duration(milliseconds: resumeMs);
          _skipPromptEngine.onUserSeek(resumeTarget);
          unawaited(_player.seek(resumeTarget));
        }
        unawaited(_player.play());
        _syncWakelock(isPlaying: true);
        unawaited(_syncPreparedCastCandidate());
        _scheduleHideControls();
      } else if (next.status == CastStatus.failed &&
          previous?.status != CastStatus.failed) {
        _castCompletionHandled = false;
        _lastPreparedCastUrl = null;
        if (!_suppressDuplicateCastFailedSnackBar) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(next.errorMessage ?? '投屏失败，该来源可能不支持投屏，可尝试切换片源'),
            ),
          );
        } else {
          _suppressDuplicateCastFailedSnackBar = false;
        }
        if (previous?.status == CastStatus.casting) {
          final resumeMs = next.lastKnownPositionMs;
          if (resumeMs != null && resumeMs > 0) {
            final resumeTarget = Duration(milliseconds: resumeMs);
            _skipPromptEngine.onUserSeek(resumeTarget);
            unawaited(_player.seek(resumeTarget));
          }
          unawaited(_player.play());
          _syncWakelock(isPlaying: true);
        }
        unawaited(_syncPreparedCastCandidate());
      }
    });

    final playback = ref.watch(provider);
    if (playback.hasValue && _openingOrOpenedPositionKey != currentKey) {
      _openingOrOpenedPositionKey = currentKey;
      final cachedCandidates = playback.value!;
      Future.microtask(
        () => _handleResolvedCandidates(currentKey, cachedCandidates),
      );
    }

    final castState = ref.watch(castControllerProvider);
    _isCasting = castState.status == CastStatus.casting;
    final castableCandidate = _candidates == null
        ? null
        : selectCastableSource(
            _candidates!,
            preferredIndex: _candidateIndex,
            lanProxyAvailable: !_lanProxyUnavailable,
          );
    final desktopWindowChannel = ref.watch(desktopWindowChannelProvider);
    final miniPlayerSupported =
        desktopWindowChannel.isSupported &&
        castState.status != CastStatus.casting;
    final overlaySuppressed = _drawerOpen || _modalSheetOpen;
    final topBarVisible =
        !_isMiniPlayer &&
        (_controlsVisible ||
            castState.isRoutePickerOpen ||
            castState.status == CastStatus.casting);
    final castButtonVisible =
        !_isMiniPlayer &&
        topBarVisible &&
        !overlaySuppressed &&
        (castableCandidate != null || castState.status == CastStatus.casting);
    final showUnsupportedCastHint =
        !_isMiniPlayer &&
        !overlaySuppressed &&
        _candidates != null &&
        _candidates!.isNotEmpty &&
        castableCandidate == null &&
        castState.status != CastStatus.casting;

    final resolvedPrefs = ref.watch(playbackPreferencesStorageProvider).value;
    if (resolvedPrefs != null) {
      _playbackPrefs = resolvedPrefs;
    }
    final downloadQueue =
        ref.watch(downloadQueueControllerProvider).value ??
        const <String, DownloadQueueItem>{};
    final isDownloaded = ref.watch(
      downloadedEpisodeForEpisodeProvider(
        widget.subjectId,
        _currentEpisode.title,
      ),
    );
    final mergedEpisodes = ref
        .watch(
          subjectEpisodesControllerProvider(
            subjectId: widget.subjectId,
            subjectName: widget.subjectName,
          ),
        )
        .value;
    _mergedEpisodes = mergedEpisodes;
    _bangumiEpisodes = ref
        .watch(
          subjectMainEpisodesControllerProvider(subjectId: widget.subjectId),
        )
        .value;
    final skipArgs = _skipProviderArgs;
    final skipPlan = ref.watch(
      episodeSkipControllerProvider(
        subjectId: skipArgs.subjectId,
        episodeNumber: skipArgs.episodeNumber,
      ),
    );

    final allSources = ref.watch(mediaSourcesProvider);
    final currentSourceBadge = sourceLabel(
      allSources,
      _currentEpisode.sourceId,
    );
    final hasPrevEpisode = _adjacentEpisode(offset: -1) != null;
    final hasNextEpisode = _adjacentEpisode(offset: 1) != null;
    if (_lastNowPlayingCanNext != hasNextEpisode ||
        _lastNowPlayingCanPrevious != hasPrevEpisode) {
      _lastNowPlayingCanNext = hasNextEpisode;
      _lastNowPlayingCanPrevious = hasPrevEpisode;
      Future.microtask(() => _pushNowPlayingMetadata(force: true));
    }

    final preferredDownloadSource = mergedEpisodes == null
        ? null
        : resolvePreferredDownloadSource(mergedEpisodes, _currentEpisode.title);
    final preferredEpisodeKey = preferredDownloadSource == null
        ? null
        : '${widget.subjectId}::${preferredDownloadSource.sourceId}::${preferredDownloadSource.title}';
    final downloadState = _downloadButtonState(
      preferredEpisodeKey == null
          ? null
          : downloadQueue[preferredEpisodeKey]?.status,
      isDownloaded.value ?? false,
    );
    final activeDownloadCount = downloadQueue.entries
        .where(
          (entry) =>
              entry.key.startsWith('${widget.subjectId}::') &&
              (entry.value.status == DownloadQueueStatus.queued ||
                  entry.value.status == DownloadQueueStatus.downloading),
        )
        .length;

    return Theme(
      data: AppTheme.dark(),
      child: PopScope(
        canPop: !_isFullscreen && !_drawerOpen && !_isMiniPlayer,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_drawerOpen) {
            setState(() => _drawerOpen = false);
            return;
          }
          if (_isMiniPlayer) {
            unawaited(_exitMiniPlayerIfNeeded());
            return;
          }
          if (_isFullscreen) {
            unawaited(_toggleFullscreen());
          }
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: MouseRegion(
              key: const Key('player-mouse-region'),
              cursor: (_isMiniPlayer || _controlsVisible || _drawerOpen)
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.none,
              onHover: _handleMouseHover,
              child: Focus(
                autofocus: true,
                onKeyEvent: _handleKeyEvent,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _toggleControls,
                        onDoubleTapDown: castState.status == CastStatus.casting
                            ? null
                            : _handleDoubleTapDown,
                        onDoubleTap: castState.status == CastStatus.casting
                            ? null
                            : _handleDoubleTap,
                        onVerticalDragStart:
                            castState.status == CastStatus.casting
                            ? null
                            : _handleVerticalDragStart,
                        onVerticalDragUpdate:
                            castState.status == CastStatus.casting
                            ? null
                            : _handleVerticalDragUpdate,
                        onHorizontalDragStart:
                            castState.status == CastStatus.casting
                            ? null
                            : _handleHorizontalDragStart,
                        onHorizontalDragUpdate:
                            castState.status == CastStatus.casting
                            ? null
                            : _handleHorizontalDragUpdate,
                        onHorizontalDragEnd:
                            castState.status == CastStatus.casting
                            ? null
                            : _handleHorizontalDragEnd,
                        onHorizontalDragCancel:
                            castState.status == CastStatus.casting
                            ? null
                            : _handleHorizontalDragCancel,
                        onLongPressStart: castState.status == CastStatus.casting
                            ? null
                            : (_) => _startTemporaryFastForward(),
                        onLongPressEnd: castState.status == CastStatus.casting
                            ? null
                            : (_) => _stopTemporaryFastForward(),
                        onLongPressCancel:
                            castState.status == CastStatus.casting
                            ? null
                            : _stopTemporaryFastForward,
                        child: playback.when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (error, stack) => ErrorRetryView(
                            message: '播放失败：$error',
                            onRetry: _retry,
                          ),
                          data: (_) => _playbackError != null
                              ? ErrorRetryView(
                                  message: '播放失败：$_playbackError',
                                  onRetry: _retry,
                                )
                              : castState.status == CastStatus.casting
                              ? CastPlaceholder(
                                  deviceName:
                                      castState.deviceName ??
                                      (castState.backend == CastBackend.airPlay
                                          ? 'AirPlay 设备'
                                          : '投屏设备'),
                                  isPlaying: _castIsPlaying,
                                  position: castState.positionMs > 0
                                      ? Duration(
                                          milliseconds: castState.positionMs,
                                        )
                                      : _player.state.position,
                                  duration: castState.durationMs > 0
                                      ? Duration(
                                          milliseconds: castState.durationMs,
                                        )
                                      : _player.state.duration,
                                  onPlayPause: () {
                                    final castNotifier = ref.read(
                                      castControllerProvider.notifier,
                                    );
                                    if (_castIsPlaying) {
                                      unawaited(castNotifier.pause());
                                    } else {
                                      unawaited(castNotifier.play());
                                    }
                                    setState(
                                      () => _castIsPlaying = !_castIsPlaying,
                                    );
                                    _pushNowPlayingMetadata(force: true);
                                  },
                                  onSeek: (value) {
                                    _skipPromptEngine.onUserSeek(value);
                                    unawaited(
                                      ref
                                          .read(castControllerProvider.notifier)
                                          .seek(value.inMilliseconds),
                                    );
                                  },
                                  onPreviousEpisode: hasPrevEpisode
                                      ? _playPreviousEpisode
                                      : null,
                                  onNextEpisode: hasNextEpisode
                                      ? _playNextEpisode
                                      : null,
                                  onOpenEpisodes: _toggleDrawer,
                                  onDisconnect: _disconnectCast,
                                )
                              : Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (widget.debugVideoBuilder != null)
                                      widget.debugVideoBuilder!(
                                        context,
                                        _videoFit,
                                      )
                                    else
                                      Video(
                                        controller: _controller!,
                                        controls: NoVideoControls,
                                        fit: _videoFit,
                                        wakelock: false,
                                      ),
                                    if (_isBuffering)
                                      Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const CircularProgressIndicator(),
                                            if (_candidates != null &&
                                                _candidateIndex <
                                                    _candidates!.length &&
                                                _candidates![_candidateIndex]
                                                    is TorrentPlaybackSource) ...[
                                              const SizedBox(height: 12),
                                              Container(
                                                key: const Key(
                                                  'bt-buffering-telemetry',
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 6,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black87,
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                                child: Text(
                                                  _btStats != null &&
                                                          (_btStats!.downloadSpeedBytesPerSec >
                                                                  0 ||
                                                              _btStats!
                                                                      .livePeers >
                                                                  0)
                                                      ? 'BT 缓冲中 · ${_btStats!.speedHumanReadable} · 节点 ${_btStats!.livePeers} · ${(_btStats!.progressFraction * 100).toStringAsFixed(1)}%'
                                                      : '正在连接 BT 节点...',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                    if (_isTempFastForward)
                      const Positioned(
                        top: 72,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: IgnorePointer(
                            child: Material(
                              color: Colors.black54,
                              borderRadius: BorderRadius.all(
                                Radius.circular(20),
                              ),
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                child: Text(
                                  '3.0x 快进中 ⏩',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_seekPreviewPosition != null)
                      Center(
                        child: IgnorePointer(
                          child: _SeekPreviewHud(
                            key: const Key('seek-preview-hud'),
                            targetPosition: _seekPreviewPosition!,
                            duration: _player.state.duration,
                          ),
                        ),
                      ),
                    if (_showVolumeHud)
                      Center(
                        child: _AdjustmentHud(
                          icon: _volumeIcon(_volume),
                          value: _volume,
                        ),
                      ),
                    if (_showBrightnessHud)
                      Center(
                        child: _AdjustmentHud(
                          icon: _brightnessIcon(_brightness),
                          value: _brightness,
                        ),
                      ),
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _screenshotFlash ? 0.6 : 0.0,
                        duration: const Duration(milliseconds: 150),
                        child: Container(color: Colors.white),
                      ),
                    ),
                    _buildDrawer(),
                    if (topBarVisible)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: PlayerTopBar(
                          title: _headerTitle(),
                          sourceBadge: currentSourceBadge,
                          onBack: () => Navigator.of(context).pop(),
                          castButtonVisible: castButtonVisible,
                          isCasting: castState.status == CastStatus.casting,
                          castingDeviceName: castState.deviceName,
                          onOpenCastSheet: _openCastSheet,
                          onUnsupportedCastTap: showUnsupportedCastHint
                              ? _showUnsupportedCastHint
                              : null,
                        ),
                      ),
                    if (!_isMiniPlayer &&
                        _controlsVisible &&
                        castState.status != CastStatus.casting)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: StreamBuilder<bool>(
                          stream: _player.stream.playing,
                          initialData: _player.state.playing,
                          builder: (context, playingSnapshot) {
                            return StreamBuilder<Duration>(
                              stream: _player.stream.position,
                              initialData: _player.state.position,
                              builder: (context, positionSnapshot) {
                                return StreamBuilder<Duration>(
                                  stream: _player.stream.duration,
                                  initialData: _player.state.duration,
                                  builder: (context, durationSnapshot) {
                                    final currentPosition =
                                        positionSnapshot.data ?? Duration.zero;
                                    final skipIntroLabel =
                                        skipPlan.opening != null &&
                                            currentPosition <
                                                skipPlan.opening!.end
                                        ? '跳过片头'
                                        : '跳过片头 +${skipPlan.fallbackOpSpanSec}s';
                                    return PlayerBottomBar(
                                      isPlaying: playingSnapshot.data ?? false,
                                      position: currentPosition,
                                      duration:
                                          durationSnapshot.data ??
                                          Duration.zero,
                                      onPlayPause: _player.playOrPause,
                                      onPreviousEpisode: hasPrevEpisode
                                          ? _playPreviousEpisode
                                          : null,
                                      onNextEpisode: hasNextEpisode
                                          ? _playNextEpisode
                                          : null,
                                      onSkipIntro: _skipIntro,
                                      onSeek: (target) {
                                        _skipPromptEngine.onUserSeek(target);
                                        unawaited(_player.seek(target));
                                      },
                                      skipSegments: skipPlan.segments,
                                      skipIntroLabel: skipIntroLabel,
                                      showVolumeControl: isDesktopPlatform(),
                                      volume: _volume * 100.0,
                                      isMuted: _isMuted,
                                      onToggleMute: isDesktopPlatform()
                                          ? _toggleMute
                                          : null,
                                      onVolumeChanged: isDesktopPlatform()
                                          ? (val) => unawaited(
                                              _setVolume(
                                                val / 100.0,
                                                showHud: false,
                                              ),
                                            )
                                          : null,
                                      currentSpeed: _currentSpeed,
                                      speedOptions: _playbackSpeeds,
                                      onSpeedSelected: (value) async {
                                        setState(() => _currentSpeed = value);
                                        if (!_isTempFastForward) {
                                          await _player.setRate(value);
                                        }
                                        final prefs =
                                            _playbackPrefs ??
                                            await _playbackPreferencesFuture;
                                        await prefs.setDefaultSpeed(value);
                                        if (mounted && !_isDisposing) {
                                          await ref
                                              .read(
                                                playbackSpeedControllerProvider
                                                    .notifier,
                                              )
                                              .setPlaybackSpeed(value);
                                        }
                                      },
                                      onTrackSwitch: _showTrackSwitchSheet,
                                      videoFit: _videoFit,
                                      onVideoFitToggle: _cycleVideoFit,
                                      onScreenshot: _takeScreenshot,
                                      downloadState: downloadState,
                                      downloadActiveCount: activeDownloadCount,
                                      onDownloadTap: () {
                                        final currentQueueStatus =
                                            preferredEpisodeKey == null
                                            ? null
                                            : downloadQueue[preferredEpisodeKey]
                                                  ?.status;
                                        if (currentQueueStatus ==
                                                DownloadQueueStatus.paused &&
                                            preferredEpisodeKey != null) {
                                          unawaited(
                                            ref
                                                .read(
                                                  downloadQueueControllerProvider
                                                      .notifier,
                                                )
                                                .resume(preferredEpisodeKey),
                                          );
                                          ScaffoldMessenger.of(
                                            context,
                                          ).showSnackBar(
                                            const SnackBar(
                                              content: Text('已恢复离线缓存'),
                                            ),
                                          );
                                          return;
                                        }
                                        final alreadyDownloaded =
                                            downloadState ==
                                            DownloadButtonState.completed;
                                        if (shouldEnqueueOnDownloadTap(
                                          alreadyDownloaded: alreadyDownloaded,
                                          preferredSource:
                                              preferredDownloadSource,
                                        )) {
                                          ref
                                              .read(
                                                downloadQueueControllerProvider
                                                    .notifier,
                                              )
                                              .enqueue(
                                                subjectId: widget.subjectId,
                                                subjectName: widget.subjectName,
                                                episode:
                                                    preferredDownloadSource!,
                                              );
                                        }
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              downloadTapMessage(
                                                alreadyDownloaded:
                                                    alreadyDownloaded,
                                                preferredSource:
                                                    preferredDownloadSource,
                                                currentSourceId:
                                                    _currentEpisode.sourceId,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                      onLineSwitch:
                                          (_candidates?.length ?? 0) > 1 &&
                                              !_isSwitchingCandidate
                                          ? _showLineSwitchSheet
                                          : null,
                                      onDrawerToggle: _toggleDrawer,
                                      onToggleMiniPlayer: miniPlayerSupported
                                          ? _toggleMiniPlayer
                                          : null,
                                      isMiniPlayer: _isMiniPlayer,
                                      anime4kPreset: _anime4kPreset,
                                      onAnime4kTap: _showAnime4kSheet,
                                      onFullscreenToggle: _toggleFullscreen,
                                      isFullscreen: _isFullscreen,
                                      onMoreMenuVisibilityChanged: (open) {
                                        if (!mounted) return;
                                        setState(() => _modalSheetOpen = open);
                                        if (open) {
                                          _hideControlsTimer?.cancel();
                                        } else {
                                          _scheduleHideControls();
                                        }
                                      },
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ),
                    if (!_isMiniPlayer &&
                        (_undoSkipBanner != null ||
                            (_activeSkipPrompt != null &&
                                (_controlsVisible ||
                                    _activeSkipPrompt!.isVisible))))
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        right: 24,
                        bottom: _controlsVisible ? 96 : 28,
                        child: SkipSegmentOverlayPill(
                          prompt: _activeSkipPrompt == null
                              ? null
                              : ActiveSkipPrompt(
                                  segment: _activeSkipPrompt!.segment,
                                  action: _activeSkipPrompt!.action,
                                  isVisible:
                                      _controlsVisible ||
                                      _activeSkipPrompt!.isVisible,
                                ),
                          undoBanner: _undoSkipBanner,
                          onSkip: () {
                            final prompt = _activeSkipPrompt;
                            if (prompt == null) return;
                            _skipPromptEngine.dismiss(prompt.segment.id);
                            setState(() => _activeSkipPrompt = null);
                            _executeSkipAction(prompt.action);
                          },
                          onDismiss: () {
                            final prompt = _activeSkipPrompt;
                            if (prompt == null) return;
                            _skipPromptEngine.dismiss(prompt.segment.id);
                            setState(() => _activeSkipPrompt = null);
                          },
                          onUndo: () {
                            final cross = _crossEpisodeUndo;
                            if (cross != null) {
                              final isValid = DateTime.now().isBefore(
                                cross.banner.expiresAt,
                              );
                              setState(() {
                                _crossEpisodeUndo = null;
                                _updateUndoSkipBanner(null);
                              });
                              if (isValid) {
                                _switchToEpisode(
                                  cross.originEpisode,
                                  resumePositionOverride:
                                      cross.banner.originPosition,
                                  initialDismissedSegment: cross.banner.segment,
                                );
                              }
                              return;
                            }
                            final cmd = _skipPromptEngine.undo();
                            setState(() => _updateUndoSkipBanner(null));
                            if (cmd != null) {
                              _executeSkipAction(cmd);
                            }
                          },
                        ),
                      ),
                    if (_isMiniPlayer)
                      Positioned.fill(
                        child: StreamBuilder<bool>(
                          stream: _player.stream.playing,
                          initialData: _player.state.playing,
                          builder: (context, playingSnapshot) {
                            return StreamBuilder<Duration>(
                              stream: _player.stream.position,
                              initialData: _player.state.position,
                              builder: (context, positionSnapshot) {
                                return StreamBuilder<Duration>(
                                  stream: _player.stream.duration,
                                  initialData: _player.state.duration,
                                  builder: (context, durationSnapshot) {
                                    return MiniPlayerOverlay(
                                      title: _displayTitle,
                                      isPlaying: playingSnapshot.data ?? false,
                                      position:
                                          positionSnapshot.data ??
                                          Duration.zero,
                                      duration:
                                          durationSnapshot.data ??
                                          Duration.zero,
                                      onTogglePlayPause: _togglePlayPause,
                                      onNextEpisode: hasNextEpisode
                                          ? _playNextEpisode
                                          : null,
                                      onExitMiniPlayer: _toggleMiniPlayer,
                                      onClosePlayer: _closePlayerFromMiniPlayer,
                                      onDragStart: () => unawaited(
                                        _desktopWindowChannel.startWindowDrag(),
                                      ),
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

DownloadButtonState _downloadButtonState(
  DownloadQueueStatus? queueStatus,
  bool isDownloaded,
) {
  if (isDownloaded || queueStatus == DownloadQueueStatus.completed) {
    return DownloadButtonState.completed;
  }
  return switch (queueStatus) {
    DownloadQueueStatus.queued => DownloadButtonState.queued,
    DownloadQueueStatus.downloading => DownloadButtonState.downloading,
    _ => DownloadButtonState.idle,
  };
}

/// Whether tapping the player's download button should actually enqueue a
/// download, given the button's current state.
bool shouldEnqueueOnDownloadTap({
  required bool alreadyDownloaded,
  required MergedEpisode? preferredSource,
}) => !alreadyDownloaded && preferredSource != null;

/// The SnackBar message to show after the player's download button is tapped.
String downloadTapMessage({
  required bool alreadyDownloaded,
  required MergedEpisode? preferredSource,
  required String currentSourceId,
}) {
  if (alreadyDownloaded) return '已下载';
  if (preferredSource == null) return '此集暂无可下载来源';
  if (preferredSource.sourceId != currentSourceId) {
    return '已加入下载队列（将从 ${preferredSource.sourceId} 下载）';
  }
  return '已加入下载队列';
}

/// Icon for the volume HUD, chosen from [volume] (0.0-1.0).
IconData _volumeIcon(double volume) {
  if (volume <= 0) return Icons.volume_off;
  if (volume < 0.5) return Icons.volume_down;
  return Icons.volume_up;
}

/// Icon for the brightness HUD, chosen from [brightness] (0.0-1.0).
IconData _brightnessIcon(double brightness) {
  if (brightness < 0.34) return Icons.brightness_low;
  if (brightness < 0.67) return Icons.brightness_medium;
  return Icons.brightness_high;
}

String _formatHudDuration(Duration duration) {
  final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = ((totalSeconds % 3600) ~/ 60).toString().padLeft(2, '0');
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:$minutes:$seconds';
  }
  return '$minutes:$seconds';
}

class _SeekPreviewHud extends StatelessWidget {
  const _SeekPreviewHud({
    super.key,
    required this.targetPosition,
    required this.duration,
  });

  final Duration targetPosition;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.swap_horiz_rounded, color: Colors.white, size: 22),
            const SizedBox(width: 8),
            Text(
              duration > Duration.zero
                  ? '${_formatHudDuration(targetPosition)} / ${_formatHudDuration(duration)}'
                  : _formatHudDuration(targetPosition),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Floating feedback shown while a vertical swipe is adjusting volume or
/// brightness. Deliberately does not use `BackdropFilter`/`ImageFilter.blur`
/// (avoids Impeller crash flutter/flutter#185506).
class _AdjustmentHud extends StatelessWidget {
  const _AdjustmentHud({required this.icon, required this.value});

  final IconData icon;
  final double value;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 28),
            const SizedBox(height: 8),
            SizedBox(
              width: 120,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  backgroundColor: Colors.white24,
                  valueColor: const AlwaysStoppedAnimation(Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${(value * 100).round()}%',
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
