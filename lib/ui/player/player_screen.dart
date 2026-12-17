// lib/ui/player/player_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:saver_gallery/saver_gallery.dart';
import 'package:screen_brightness/screen_brightness.dart';

import '../../app/theme/app_theme.dart';
import '../../data/download/downloaded_episode_repository.dart';
import '../../data/play/airplay_cast_channel.dart';
import '../../data/play/playback_position_storage.dart';
import '../../domain/download/download_queue_controller.dart';
import '../../domain/download/download_source_resolver.dart';
import '../../domain/download/local_file_playback_source.dart';
import '../../domain/media/media_registry.dart';
import '../../domain/media/media_source.dart';
import '../../domain/play/cast_controller.dart';
import '../../domain/play/cast_eligibility.dart';
import '../../domain/play/cast_state.dart';
import '../../domain/play/episode_play_controller.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/settings/playback_speed_controller.dart';
import '../../domain/settings/proxy_settings_controller.dart';
import '../common/error_retry_view.dart';
import '../download/download_badge_button.dart';
import '../home/trending_carousel.dart' show isDesktopPlatform;
import '../subject/episode_source_grid.dart';
import 'cast_placeholder.dart';
import 'line_switch_sheet.dart';
import 'player_bottom_bar.dart';
import 'player_top_bar.dart';

/// Playback speed presets offered in the speed-selection menu.
const _playbackSpeeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// Below this, resuming would be indistinguishable from starting over, so
/// don't bother seeking (and don't bother persisting positions this
/// small either -- see `_savePosition`).
const _minResumePosition = Duration(seconds: 5);

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.episode,
    required this.subjectId,
    required this.subjectName,
  });

  final MergedEpisode episode;

  /// Together with [subjectName], used to look up the full episode list
  /// (via [subjectEpisodesControllerProvider]) so playback can
  /// auto-advance to the next episode from the same source when the
  /// current one finishes -- see `_maybePlayNextEpisode`.
  final int subjectId;
  final String subjectName;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  final _player = Player();
  late final _controller = VideoController(_player);
  late MergedEpisode _currentEpisode;

  /// Set when media_kit reports a playback error *after* a source was
  /// already opened successfully (i.e. after `AsyncData` -- see the
  /// design doc's "播放页 - 播放本身失败" row). Address-resolution
  /// failures are handled by `episodePlayControllerProvider`'s own
  /// `AsyncError` instead; this field is strictly for the second kind of
  /// failure.
  String? _playbackError;

  /// Whether the underlying media_kit `Player` is currently buffering --
  /// i.e. has an `open()` in flight or is stalled mid-playback waiting
  /// for more data. Distinct from `episodePlayControllerProvider`'s own
  /// `AsyncLoading`/`AsyncData`, which only reflects whether a playback
  /// URL has been *resolved*, not whether the player has actually opened
  /// it and rendered a first frame. Starts `true` so the loading overlay
  /// stays up until the very first `_player.open()` call resolves this
  /// via `_player.stream.buffering`.
  bool _isBuffering = true;

  List<MediaPlaybackSource>? _candidates;
  int _candidateIndex = 0;
  bool _isSwitchingCandidate = false;

  /// Optimistic local mirror of the native cast `AVPlayer`'s play/pause
  /// state, toggled on each `CastPlaceholder` tap. `CastEvent` has no
  /// "playing changed" event type -- the native side only ever reports
  /// `activated`/`deactivated`/`failed` -- so there is no ground truth
  /// to read this from; `_player.state.playing` is NOT a valid
  /// substitute, since the local player is unconditionally paused for
  /// the entire duration of a cast session (see the
  /// `castControllerProvider` listener in `build()`), making it
  /// permanently `false` while casting. Reset to `true` whenever a
  /// cast session (re)starts, since `startCast`/a takeover both begin
  /// playback immediately on the native side.
  bool _castIsPlaying = true;

  StreamSubscription<bool>? _completedSubscription;
  StreamSubscription<bool>? _bufferingSubscription;

  /// Guards against the mid-playback stall (buffering with no progress)
  /// hanging forever -- e.g. a `TorrentPlaybackSource` whose swarm has
  /// no seeders for the needed piece. Armed whenever
  /// `_player.stream.buffering` reports `true`, cancelled the moment it
  /// reports `false` again (see the listener in `initState`); if it
  /// fires, [_handleBufferTimeout] falls back to the next candidate
  /// (or surfaces an error if none remain), mirroring how the error
  /// listener already handles outright playback failures.
  Timer? _bufferTimeoutTimer;
  bool _hasAdvancedToNextEpisode = false;
  bool _drawerOpen = false;
  bool _controlsVisible = true;
  Timer? _hideControlsTimer;

  Timer? _savePositionTimer;

  // --- Volume/brightness swipe gesture state ---
  // (see `_handleVerticalDragUpdate`/`_adjustVolume`/`_adjustBrightness`).
  // Values are 0.0-1.0 fractions, matching both plugins' own scale.
  double _volume = 1;
  double _brightness = 1;
  bool _showVolumeHud = false;
  bool _showBrightnessHud = false;
  double? _dragStartX;
  Timer? _hudHideTimer;

  // --- Screenshot feedback ---
  bool _screenshotFlash = false;
  Timer? _screenshotFlashTimer;

  /// Captured once, synchronously, while the widget is still safely
  /// mounted. `_savePosition`/`_clearSavedPosition` need this from
  /// `dispose()` (to do a final save/clear on the way out), and `ref` is
  /// unsafe to touch by the time `dispose()` runs -- Riverpod asserts on
  /// any `ref.read`/`ref.watch` call there ("Using ref when a widget is
  /// about to or has been unmounted is unsafe"). Reading the future here
  /// in `initState` instead avoids ever needing `ref` again for this.
  late final Future<PlaybackPositionStorage> _storageFuture;

  /// Same caching rationale as [_storageFuture]: `dispose()`'s
  /// `setButtonVisible(false)` safety net (see below) needs this, and
  /// `ref` is unsafe to touch by the time `dispose()` runs. Caching the
  /// resolved channel in `initState` -- rather than calling
  /// `ref.read(airPlayCastChannelProvider)` directly from `dispose()` --
  /// avoids the same `StateError` this pattern was already introduced
  /// to prevent (see `AirPlayButton`'s identical `_channel` field for
  /// the same reasoning).
  late final AirPlayCastChannel _castChannel;

  /// Identifies `_currentEpisode` (the actually-playing episode, which
  /// may have advanced past [PlayerScreen.episode]) for
  /// [PlaybackPositionStorage]. Episodes have no other stable identity
  /// than `sourceId` + `title` (see `MediaEpisode`'s doc comment);
  /// combined with `subjectId`, this is unique enough in practice.
  String get _positionKey =>
      '${widget.subjectId}::${_currentEpisode.sourceId}::${_currentEpisode.title}';

  @override
  void initState() {
    super.initState();
    _currentEpisode = widget.episode;
    _storageFuture = ref.read(playbackPositionStorageProvider.future);
    _castChannel = ref.read(airPlayCastChannelProvider);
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
    _player.stream.error.listen((message) {
      if (!mounted) return;
      final candidates = _candidates;
      // `candidates == null` means a retry/re-resolution is in flight (see
      // `_retry()`, which clears `_candidates` before invalidating the
      // provider) and this error belongs to a stale, already-superseded
      // player state -- ignore it and let the incoming `AsyncLoading`/
      // `AsyncData` from `playback.when(...)` drive the UI instead of
      // racing with it.
      if (candidates == null) return;
      if (_candidateIndex + 1 < candidates.length) {
        // Another line is available -- silently advance and retry
        // without surfacing an error to the user. Does not distinguish
        // "failed to open" from "failed mid-stream"; both are handled
        // identically per the design spec.
        final previousCandidate = candidates[_candidateIndex];
        _candidateIndex++;
        unawaited(previousCandidate.dispose());
        _openCandidate(candidates[_candidateIndex]).catchError((Object e) {
          // `_openCandidate` itself failed (e.g. `_player.open()` threw
          // for the fallback candidate) -- without this, the exception
          // would become an unobserved async error and playback would
          // silently strand with no error UI and no way to recover.
          if (mounted) setState(() => _playbackError = e.toString());
        });
        return;
      }
      setState(() => _playbackError = message);
    });
    _completedSubscription = _player.stream.completed.listen((completed) {
      if (completed) {
        unawaited(_clearSavedPosition());
        _maybePlayNextEpisode();
      }
    });
    // Periodically persist the current position so playback can resume
    // from roughly the same spot after leaving and reopening this
    // episode. A period, rather than saving on every position update, is
    // enough resolution for "resume where I left off" and avoids writing
    // to SharedPreferences several times a second.
    _savePositionTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_savePosition()),
    );
    // media_kit's native backend (libmpv/ffmpeg) makes its own network
    // connections and does NOT pick up the app's Dio-configured proxy
    // (see `dioProvider`/`proxy_dio_config.dart`) -- that proxy is wired
    // only into the Dio HTTP client used for metadata API calls, never
    // into the video player. On networks where a playback source's CDN
    // (e.g. 稀饭动漫's `moedot.net`) is only reachable through the
    // configured proxy, this caused every playback attempt to fail with
    // "Failed to open ..." or "tcp: ffurl_read returned ..." even though
    // the app-level proxy setting was already correctly configured and
    // working for all other network calls. Fix: forward the same proxy
    // URL to libmpv via its `http-proxy` property, which ffmpeg's HTTP
    // protocol layer honors for all subsequent network I/O.
    //
    // This is now done per-candidate in `_openCandidate` (right before
    // `_player.open`) rather than once here, because a BT candidate's
    // URL is a loopback address (`http://127.0.0.1:<port>/...`, served
    // locally by the rqbit sidecar) and must NEVER be routed through
    // the configured proxy -- most HTTP proxies refuse to forward
    // requests to loopback/private addresses at all (SSRF protection),
    // so doing so turns a perfectly healthy local stream into another
    // "Failed to open ..." error. Setting `http-proxy` globally once
    // here can't distinguish between a remote-CDN candidate (needs the
    // proxy) and a BT candidate (must bypass it), so the decision has
    // to be made per-URL, at open time.
    // We show our own HUD for volume/brightness swipes (see
    // `_AdjustmentHud`), so suppress each platform's native
    // volume-changed overlay to avoid a duplicate indicator.
    unawaited(FlutterVolumeController.updateShowSystemUI(false));
    unawaited(_initVolumeAndBrightness());
    _scheduleHideControls();
  }

  Future<void> _initVolumeAndBrightness() async {
    try {
      final volume = await FlutterVolumeController.getVolume();
      if (volume != null && mounted) setState(() => _volume = volume);
    } on Object {
      // Best-effort only -- if the platform can't report the current
      // volume, the gesture still works from whatever `_volume` already
      // is, just possibly out of sync with the system value initially.
    }
    if (isDesktopPlatform()) return;
    try {
      final brightness = await ScreenBrightness().application;
      if (mounted) setState(() => _brightness = brightness);
    } on Object {
      // Same rationale as above.
    }
  }

  /// Forwards the app's configured proxy to libmpv's `http-proxy`
  /// property, *unless* this candidate must be reached directly. Two
  /// independent reasons to bypass it:
  ///
  ///  * [playableUrl] is a loopback address (`127.0.0.1`, `::1`, or
  ///    `localhost`) -- e.g. a BT candidate's local rqbit stream URL.
  ///    Loopback traffic must never be routed through the proxy: most
  ///    proxies refuse to forward requests to loopback/private
  ///    addresses, which would turn a healthy local stream into a
  ///    "Failed to open" error.
  ///  * [source] sets [MediaPlaybackSource.prefersDirectConnection],
  ///    i.e. its CDN is mainland-China-only and unroutable via a typical
  ///    overseas proxy exit (see `AgedmPlaybackSource`).
  ///
  /// In either case any previously-set proxy is explicitly cleared (empty
  /// string) so a prior remote candidate's proxy setting can't leak into
  /// this one.
  ///
  /// [playableUrl] must be [MediaPlaybackSource.prepare]'s return value,
  /// not `source.url` -- the latter throws for BT candidates until
  /// `prepare()` has run, and it is precisely the prepared URL that is
  /// loopback.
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

  /// Relaxes ffmpeg's local-file-read whitelist so mpv's HLS demuxer can
  /// open a key file saved alongside a downloaded playlist (see
  /// `HlsDownloader`'s `#EXT-X-KEY` handling). Scoped to only apply when
  /// opening a [LocalFilePlaybackSource] -- never for network playback of
  /// a third-party-hosted m3u8, since this option weakens a security
  /// boundary and downloaded files are the only ones this app writes
  /// (and therefore fully trusts) itself.
  Future<void> _configureDemuxerOptions(MediaPlaybackSource source) async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    await platform.setProperty(
      'demuxer-lavf-o',
      source is LocalFilePlaybackSource ? 'allowed_extensions=ALL' : '',
    );
  }

  /// Whether [url]'s host is a loopback address. Used to detect BT
  /// candidates (served locally by the rqbit sidecar at
  /// `http://127.0.0.1:<port>/...`) so their traffic can bypass the
  /// configured proxy -- see `_configureProxy`.
  bool _isLoopbackUrl(String url) {
    final host = Uri.tryParse(url)?.host;
    return host == '127.0.0.1' || host == '::1' || host == 'localhost';
  }

  Future<void> _savePosition() async {
    final position = _player.state.position;
    if (position < _minResumePosition) return;
    final storage = await _storageFuture;
    await storage.setPosition(_positionKey, position.inMilliseconds);
  }

  Future<void> _clearSavedPosition() async {
    final storage = await _storageFuture;
    await storage.clearPosition(_positionKey);
  }

  Future<void> _maybeResumePosition() async {
    final storage = await _storageFuture;
    final savedMs = storage.getPosition(_positionKey);
    if (savedMs == null) return;
    await _player.seek(Duration(milliseconds: savedMs));
  }

  /// Records which half of the screen a vertical drag started in --
  /// [_handleVerticalDragUpdate] uses this to decide whether the drag
  /// adjusts brightness (left half) or volume (right half), matching the
  /// convention used by most video apps.
  void _handleVerticalDragStart(DragStartDetails details) {
    _dragStartX = details.globalPosition.dx;
  }

  /// Left half of the screen adjusts brightness, right half adjusts
  /// volume -- both by the same fraction of screen height the finger has
  /// moved, so a full-height drag goes from 0% to 100%. Brightness is
  /// skipped entirely on desktop (no touch screen to swipe on, and
  /// mouse-drag-to-dim would be surprising); volume works everywhere.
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

  Future<void> _adjustVolume(double delta) async {
    final volume = (_volume + delta).clamp(0.0, 1.0);
    setState(() {
      _volume = volume;
      _showVolumeHud = true;
      _showBrightnessHud = false;
    });
    _scheduleHideHud();
    await FlutterVolumeController.setVolume(volume);
  }

  Future<void> _adjustBrightness(double delta) async {
    final brightness = (_brightness + delta).clamp(0.0, 1.0);
    setState(() {
      _brightness = brightness;
      _showBrightnessHud = true;
      _showVolumeHud = false;
    });
    _scheduleHideHud();
    await ScreenBrightness().setApplicationScreenBrightness(brightness);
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

  /// Fixed (non-remappable, for now) keyboard shortcuts: space play/pause,
  /// left/right seek ±10s, up/down adjust volume ±5%, F toggle fullscreen.
  /// Only handles [KeyDownEvent]s -- key-up/repeat events are ignored so
  /// each press only fires the action once.
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.space:
        _player.playOrPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        unawaited(_seekBy(const Duration(seconds: -10)));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        unawaited(_seekBy(const Duration(seconds: 10)));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        unawaited(_adjustVolume(0.05));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        unawaited(_adjustVolume(-0.05));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyF:
        unawaited(_toggleFullscreen());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyE:
        _toggleDrawer();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        if (_drawerOpen) {
          setState(() => _drawerOpen = false);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      default:
        return KeyEventResult.ignored;
    }
  }

  Future<void> _seekBy(Duration delta) async {
    final target = _player.state.position + delta;
    await _player.seek(target.isNegative ? Duration.zero : target);
  }

  Future<void> _toggleFullscreen() async {
    if (!mounted) return;
    if (isFullscreen(context)) {
      await exitFullscreen(context);
    } else {
      await enterFullscreen(context);
    }
  }

  void _toggleDrawer() {
    setState(() => _drawerOpen = !_drawerOpen);
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controlsVisible = false);
    });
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

  /// Saves a screenshot of the current video frame to the device gallery.
  /// `saver_gallery` (unlike media_kit's own `Player.screenshot()`, which
  /// is cross-platform) only ships native implementations for
  /// Android/iOS/OHOS, so desktop gets a plain "not supported" message
  /// instead of a broken attempt.
  Future<void> _takeScreenshot() async {
    if (isDesktopPlatform()) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('暂未支持保存截图')));
      }
      return;
    }
    final bytes = await _player.screenshot();
    if (bytes == null || !mounted) return;
    final result = await SaverGallery.saveImage(
      bytes,
      fileName: 'animeko_${DateTime.now().millisecondsSinceEpoch}.jpg',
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

  /// Called when media_kit reports playback has run to completion. Looks
  /// up the same-source episode list (via
  /// [subjectEpisodesControllerProvider]) to find the episode right after
  /// `_currentEpisode` (the actually-playing episode, not the immutable
  /// [PlayerScreen.episode] this screen was constructed with); if one
  /// exists, advances playback in place by updating `_currentEpisode` via
  /// `setState` -- no navigation, no new screen. Matches episodes by
  /// `title` within the same [MergedEpisode.sourceId] (episodes have no
  /// other stable identity -- see `MediaEpisode`'s doc comment).
  ///
  /// Guarded by [_hasAdvancedToNextEpisode], which stays armed (`true`)
  /// from the moment an advance is decided here until the
  /// newly-selected episode's media has actually finished opening --
  /// disarmed only inside the `ref.listen(provider, ...)` side effect in
  /// `build()`, after `_player.open`/`setRate`/`_maybeResumePosition`
  /// have all completed for the new episode. `setState` itself runs
  /// synchronously and returns long before that point, so disarming the
  /// guard right after it (as an earlier version of this method did)
  /// would leave a window during which a duplicate/rapid-fire
  /// `completed: true` event -- e.g. a second event for the episode
  /// that just finished, arriving slightly later as its own async
  /// stream event -- could trigger another, unwanted advance and skip
  /// two episodes instead of one. Keeping the guard armed for this
  /// whole window closes that gap.
  void _maybePlayNextEpisode() {
    if (_hasAdvancedToNextEpisode || !mounted) return;
    final episodes = ref
        .read(
          subjectEpisodesControllerProvider(
            subjectId: widget.subjectId,
            subjectName: widget.subjectName,
          ),
        )
        .value;
    if (episodes == null) return;
    final sameSource = episodes
        .where((e) => e.sourceId == _currentEpisode.sourceId)
        .toList();
    final currentIndex = sameSource.indexWhere(
      (e) => e.title == _currentEpisode.title,
    );
    if (currentIndex == -1 || currentIndex + 1 >= sameSource.length) return;
    final next = sameSource[currentIndex + 1];
    _hasAdvancedToNextEpisode = true;
    setState(() {
      _currentEpisode = next;
    });
  }

  @override
  void dispose() {
    unawaited(_completedSubscription?.cancel());
    unawaited(_bufferingSubscription?.cancel());
    _savePositionTimer?.cancel();
    _hideControlsTimer?.cancel();
    _bufferTimeoutTimer?.cancel();
    unawaited(_savePosition());
    _hudHideTimer?.cancel();
    _screenshotFlashTimer?.cancel();
    // Restore each platform's own volume-changed overlay and, on mobile,
    // hand screen brightness back to whatever the system had it at
    // before this screen changed it (neither of these `ref`/context, so
    // -- unlike `_savePosition` -- they're safe to fire from `dispose()`
    // directly, no `_storageFuture`-style caching needed).
    unawaited(FlutterVolumeController.updateShowSystemUI(true));
    if (!isDesktopPlatform()) {
      unawaited(ScreenBrightness().resetApplicationScreenBrightness());
    }
    // media_kit has a known crash where disposing a Player while it is
    // still playing (i.e. without calling `stop()` first) can invoke a
    // native FFI callback after it has already been freed, causing a
    // hard native crash ("Callback invoked after it has been deleted").
    // Calling `stop()` before `dispose()` is the mitigation recommended
    // by media_kit maintainers. See media-kit/media-kit#1324, #1340,
    // #1348 (upstream bug, not fixed in the version pinned in
    // pubspec.lock as of this fix).
    //
    // `State.dispose()` cannot be `async`, so this is fire-and-forget.
    unawaited(_castChannel.setButtonVisible(false));
    unawaited(_disposePlayer());
    super.dispose();
  }

  Future<void> _disposePlayer() async {
    await _player.stop();
    await _player.dispose();
  }

  void _retry() {
    setState(() => _playbackError = null);
    // Release the currently-open candidate (e.g. a `TorrentPlaybackSource`
    // holding a live torrent download) before the provider re-resolves
    // and opens a new one -- see `MediaPlaybackSource.dispose()`.
    final previousCandidates = _candidates;
    if (previousCandidates != null) {
      unawaited(previousCandidates[_candidateIndex].dispose());
    }
    _candidateIndex = 0;
    // Clear `_candidates` (not just the index) so the error listener
    // above ignores any stale error event that fires for the
    // about-to-be-superseded player state while the provider is
    // re-resolving -- see that listener's `candidates == null` guard.
    _candidates = null;
    ref.invalidate(
      episodePlayControllerProvider(
        episode: _currentEpisode,
        subjectId: widget.subjectId,
      ),
    );
  }

  Future<void> _openCandidate(MediaPlaybackSource source) async {
    // Close the gap between the `data` branch of `playback.when(...)`
    // rendering (i.e. `episodePlayControllerProvider` resolved a
    // playback URL) and media_kit's own `stream.buffering` event
    // actually firing (which happens asynchronously after `open()` is
    // called) -- without this, there's a brief window where the loading
    // overlay would incorrectly disappear.
    if (mounted) setState(() => _isBuffering = true);
    final playableUrl = await source.prepare();
    await _configureProxy(source, playableUrl);
    await _configureDemuxerOptions(source);
    await _player.open(Media(playableUrl, httpHeaders: source.headers));
    final speed = await ref.read(playbackSpeedControllerProvider.future);
    await _player.setRate(speed);
    await _maybeResumePosition();
    if (mounted) _hasAdvancedToNextEpisode = false;
  }

  /// Starts native AirPlay playback for [source], called when
  /// `CastController` transitions into `CastStatus.casting`. Wrapped in
  /// try/catch for the same reason the `ref.listen(provider, ...)`
  /// listener above wraps `_openCandidate` in one: `startCast` is a
  /// bare `MethodChannel.invokeMethod` call, and a synchronous
  /// rejection from the native side here has no other path back to
  /// `CastController`'s event-stream-driven state machine (that stream
  /// only reacts to events the native side later *pushes*, not to this
  /// call's own immediate failure) -- without this, the local player
  /// would be left paused with no recovery and no feedback.
  Future<void> _startCasting(
    MediaPlaybackSource source,
    AirPlayCastChannel channel,
  ) async {
    try {
      final playableUrl = await source.prepare();
      await channel.startCast(
        url: playableUrl,
        headers: source.headers,
        positionMs: _player.state.position.inMilliseconds,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('投屏失败：$e')));
      unawaited(_player.play());
    }
  }

  /// Manually switches to a different playback candidate at [newIndex]
  /// (e.g. a different BT release/subtitle group, or a different CDN
  /// line), preserving the current in-memory playback position. Disposes
  /// the previously-open candidate first, matching the fire-and-forget
  /// `unawaited(dispose())` pattern used by the automatic fallback paths
  /// above and by `_retry()`.
  ///
  /// Guarded by [_isSwitchingCandidate]: a second call while one is
  /// already in flight is a no-op, same idiom as the `candidates == null`
  /// staleness checks elsewhere in this class. Without this, reopening
  /// the line-switch sheet and picking a second candidate before the
  /// first `_openCandidate` call (which can take several seconds, e.g.
  /// for a BT candidate needing `prepare()`) has finished would race
  /// both calls against `_candidateIndex` and `_player`, and the button
  /// in `PlayerBottomBar` is disabled while this flag is set as the
  /// primary defense -- the flag itself is the correctness backstop for
  /// any race that slips through (e.g. a rapid double-tap before the
  /// `setState` in the `finally` block below propagates).
  Future<void> _switchToCandidate(int newIndex) async {
    final candidates = _candidates;
    if (candidates == null ||
        newIndex == _candidateIndex ||
        _isSwitchingCandidate) {
      return;
    }
    _isSwitchingCandidate = true;
    try {
      final capturedPosition = _player.state.position;
      final previous = candidates[_candidateIndex];
      unawaited(previous.dispose());
      _candidateIndex = newIndex;
      await _openCandidate(candidates[newIndex]);
      // `_openCandidate` -> `_maybeResumePosition()` seeks to the
      // last *persisted* (SharedPreferences) position, not the in-memory
      // position at the moment of switching -- overwrite it with the
      // captured value so manual line switches preserve exactly where
      // playback was, matching mainstream video players' behavior.
      await _player.seek(capturedPosition);
    } finally {
      _isSwitchingCandidate = false;
      if (mounted) setState(() {});
    }
  }

  void _showLineSwitchSheet() {
    final candidates = _candidates;
    if (candidates == null) return;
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
    );
  }

  /// Falls back to the next candidate (or surfaces an error) when
  /// buffering has been stuck for [_bufferTimeoutTimer]'s duration with
  /// no progress -- e.g. a `TorrentPlaybackSource` stalled with no
  /// seeders for the needed piece. Mirrors the same-shaped fallback in
  /// the `_player.stream.error` listener in `initState`, just triggered
  /// by a timeout instead of an explicit error event.
  void _handleBufferTimeout() {
    _bufferTimeoutTimer = null;
    if (!mounted) return;
    final candidates = _candidates;
    if (candidates == null) return;
    if (_candidateIndex + 1 < candidates.length) {
      final previousCandidate = candidates[_candidateIndex];
      _candidateIndex++;
      unawaited(previousCandidate.dispose());
      _openCandidate(candidates[_candidateIndex]).catchError((Object e) {
        if (mounted) setState(() => _playbackError = e.toString());
      });
    } else {
      setState(() => _playbackError = '缓冲超时，未找到可用线路');
    }
  }

  /// Renders the collapsible episode/source drawer. `child` is `null`
  /// (rather than an always-mounted widget sized to zero width) whenever
  /// the drawer is closed, so its content subtree -- in particular
  /// [EpisodeSourceGrid] -- fully unmounts instead of merely shrinking.
  /// This is intentional: [EpisodeSourceGrid] keeps its own filter-chip
  /// selection as internal state, and unmounting is what makes that
  /// state reset to the currently playing source every time the drawer
  /// reopens, rather than carrying over the last browsing filter.
  ///
  /// `onEpisodeSelected` arms [_hasAdvancedToNextEpisode] (`true`) the
  /// same way [_maybePlayNextEpisode] arms it before its own
  /// `_currentEpisode`-changing `setState` -- this is not specific to
  /// auto-advance. The guard's disarm, in `build()`'s
  /// `ref.listen(provider, ...)` callback, is generic: it resets to
  /// `false` once whatever episode is *currently* `_currentEpisode` has
  /// actually finished opening, regardless of whether that episode
  /// became current via auto-advance or manual selection here. Arming on
  /// every switch trigger is what closes the race where the user picks a
  /// new episode from the drawer while the old one is still loaded and
  /// media_kit fires a stale/duplicate `completed: true` event for it:
  /// without the guard armed, `_maybePlayNextEpisode` would run
  /// unguarded during that window, read the already-updated
  /// `_currentEpisode`, and silently advance past the episode the user
  /// just selected.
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
                            setState(() {
                              _currentEpisode = episode;
                              _hasAdvancedToNextEpisode = true;
                              _drawerOpen = false;
                            });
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
    final provider = episodePlayControllerProvider(
      episode: _currentEpisode,
      subjectId: widget.subjectId,
    );
    // `player.open` is a command, not a declarative value -- it must run
    // as a side effect exactly once per successful resolution, not on
    // every `build()` (see design doc "数据流" step 3).
    ref.listen(provider, (previous, next) {
      next.whenData((candidates) async {
        _candidates = candidates;
        _candidateIndex = 0;
        if (mounted) setState(() => _playbackError = null);
        try {
          await _openCandidate(candidates[_candidateIndex]);
          // The native cast `AVPlayer` is a single shared instance, not
          // scoped per `PlayerScreen` -- so if a previous episode's
          // screen left a cast session active (the user navigated away
          // without disconnecting AirPlay, which this app has no
          // `stopCast` method to force anyway), that session is still
          // playing the *old* episode's URL when this new screen opens.
          // `ref.listen(castControllerProvider, ...)` below only reacts
          // to *transitions*, so it would never fire here (global status
          // stays `casting` throughout) and this episode would silently
          // never be cast. Mirroring how Chromecast-enabled apps keep
          // casting whatever just started playing locally, this screen
          // takes over the still-active session with its own candidate.
          if (mounted &&
              ref.read(castControllerProvider).status == CastStatus.casting) {
            setState(() => _castIsPlaying = true);
            unawaited(
              _startCasting(
                candidates[_candidateIndex],
                ref.read(airPlayCastChannelProvider),
              ),
            );
            unawaited(_player.pause());
          }
        } catch (e) {
          // Without this, a failure here (e.g. `_player.open()` itself
          // throwing for candidate 0) would become an unobserved async
          // error -- `whenData`'s callback isn't awaited by `ref.listen`,
          // so nothing else would ever surface it to the UI.
          if (mounted) setState(() => _playbackError = e.toString());
        }
      });
    });
    ref.listen(castControllerProvider, (previous, next) {
      final channel = ref.read(airPlayCastChannelProvider);
      if (next.status == CastStatus.casting &&
          previous?.status != CastStatus.casting) {
        final candidates = _candidates;
        if (candidates == null) return;
        if (mounted) setState(() => _castIsPlaying = true);
        unawaited(_startCasting(candidates[_candidateIndex], channel));
        unawaited(_player.pause());
      } else if (previous?.status == CastStatus.casting &&
          next.status == CastStatus.idle) {
        final resumeMs = next.lastKnownPositionMs;
        if (resumeMs != null) {
          unawaited(_player.seek(Duration(milliseconds: resumeMs)));
        }
        unawaited(_player.play());
      } else if (next.status == CastStatus.failed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(next.errorMessage ?? '投屏失败，该来源可能不支持投屏，可尝试切换片源'),
          ),
        );
        unawaited(_player.play());
      }
    });
    final currentCandidate = _candidates != null && _candidates!.isNotEmpty
        ? _candidates![_candidateIndex]
        : null;
    final castButtonVisible =
        currentCandidate != null && isCastable(currentCandidate);
    final castState = ref.watch(castControllerProvider);
    final playback = ref.watch(provider);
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
    final activeDownloadCount = downloadQueue.keys
        .where((key) => key.startsWith('${widget.subjectId}::'))
        .length;

    return Theme(
      data: AppTheme.dark(),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Focus(
            autofocus: true,
            onKeyEvent: _handleKeyEvent,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _toggleControls,
              onVerticalDragStart: _handleVerticalDragStart,
              onVerticalDragUpdate: _handleVerticalDragUpdate,
              child: Stack(
                children: [
                  playback.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, stack) =>
                        ErrorRetryView(message: '播放失败：$error', onRetry: _retry),
                    data: (_) => _playbackError != null
                        ? ErrorRetryView(
                            message: '播放失败：$_playbackError',
                            onRetry: _retry,
                          )
                        : castState.status == CastStatus.casting
                        ? CastPlaceholder(
                            deviceName: castState.deviceName ?? 'AirPlay 设备',
                            isPlaying: _castIsPlaying,
                            position: _player.state.position,
                            duration: _player.state.duration,
                            onPlayPause: () {
                              final channel = ref.read(
                                airPlayCastChannelProvider,
                              );
                              if (_castIsPlaying) {
                                unawaited(channel.pause());
                              } else {
                                unawaited(channel.play());
                              }
                              setState(() => _castIsPlaying = !_castIsPlaying);
                            },
                            onSeek: (value) => unawaited(
                              ref
                                  .read(airPlayCastChannelProvider)
                                  .seek(value.inMilliseconds),
                            ),
                          )
                        // media_kit_video's default AdaptiveVideoControls is
                        // disabled (controls: NoVideoControls) -- this app
                        // renders its own custom top/bottom control bars
                        // instead (see PlayerTopBar/PlayerBottomBar).
                        //
                        // `_isBuffering` overlay covers the gap between
                        // `episodePlayControllerProvider` resolving a
                        // playback URL (this `data` branch) and
                        // media_kit actually opening/buffering that URL
                        // and rendering a first frame -- without it, the
                        // screen would otherwise go black with no
                        // indication that it's still loading (also
                        // covers mid-playback rebuffering stalls).
                        : Stack(
                            children: [
                              Video(
                                controller: _controller,
                                controls: NoVideoControls,
                              ),
                              if (_isBuffering)
                                const Center(
                                  child: CircularProgressIndicator(),
                                ),
                            ],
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
                  // Screenshot flash feedback -- plain white flash, not a
                  // BackdropFilter/blur (see `_AdjustmentHud`'s doc comment
                  // for why), ignoring pointer events so it never blocks
                  // taps while fading.
                  IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _screenshotFlash ? 0.6 : 0.0,
                      duration: const Duration(milliseconds: 150),
                      child: Container(color: Colors.white),
                    ),
                  ),
                  _buildDrawer(),
                  if (_controlsVisible)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: PlayerTopBar(
                        title:
                            '${widget.subjectName} · ${_currentEpisode.title}',
                        onBack: () => Navigator.of(context).pop(),
                        onScreenshot: _takeScreenshot,
                        castButtonVisible: castButtonVisible,
                      ),
                    ),
                  // Hidden while casting: it drives the local, paused
                  // `_player` directly (`onPlayPause: _player.playOrPause`
                  // below), so showing it alongside `CastPlaceholder`'s own
                  // controls would risk a tap resuming local playback (and
                  // local audio) concurrently with the AirPlay cast.
                  if (_controlsVisible &&
                      castState.status != CastStatus.casting)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Consumer(
                        builder: (context, ref, _) {
                          final speed =
                              ref
                                  .watch(playbackSpeedControllerProvider)
                                  .value ??
                              1.0;
                          return StreamBuilder<bool>(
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
                                      return PlayerBottomBar(
                                        isPlaying:
                                            playingSnapshot.data ?? false,
                                        position:
                                            positionSnapshot.data ??
                                            Duration.zero,
                                        duration:
                                            durationSnapshot.data ??
                                            Duration.zero,
                                        onPlayPause: _player.playOrPause,
                                        onSeek: _player.seek,
                                        currentSpeed: speed,
                                        speedOptions: _playbackSpeeds,
                                        onSpeedSelected: (value) async {
                                          await _player.setRate(value);
                                          await ref
                                              .read(
                                                playbackSpeedControllerProvider
                                                    .notifier,
                                              )
                                              .setPlaybackSpeed(value);
                                        },
                                        downloadState: downloadState,
                                        downloadActiveCount:
                                            activeDownloadCount,
                                        onDownloadTap: () {
                                          final alreadyDownloaded =
                                              downloadState ==
                                              DownloadButtonState.completed;
                                          if (shouldEnqueueOnDownloadTap(
                                            alreadyDownloaded:
                                                alreadyDownloaded,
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
                                                  subjectName:
                                                      widget.subjectName,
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
                                        onFullscreenToggle: _toggleFullscreen,
                                        isFullscreen: isFullscreen(context),
                                      );
                                    },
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
/// download, given the button's current state. Extracted as a pure
/// function (alongside [downloadTapMessage]) so this branching is
/// unit-testable without a real `Player`/widget tree.
///
/// Never enqueues when the episode is already downloaded (avoids silently
/// re-downloading over a completed file) or when no registered HTTP source
/// has this episode at all.
bool shouldEnqueueOnDownloadTap({
  required bool alreadyDownloaded,
  required MergedEpisode? preferredSource,
}) => !alreadyDownloaded && preferredSource != null;

/// The SnackBar message to show after the player's download button is
/// tapped.
///
/// Bug fix: previously, tapping the button while watching from a source
/// that is itself directly downloadable (e.g. xifan) enqueued the download
/// but showed no feedback at all -- the only "confirmation" was the
/// button's icon quietly changing, which is easy to miss (see the "点击
/// 下载按钮没有效果" bug report). This function is called unconditionally
/// on every tap so every outcome -- already downloaded, no source
/// available, enqueued from the current source, or enqueued from a
/// different source -- always shows something.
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

/// Floating feedback shown while a vertical swipe is adjusting volume or
/// brightness (see `_handleVerticalDragUpdate`). Deliberately does not use
/// `BackdropFilter`/`ImageFilter.blur` -- layering either over the video
/// surface is a known source of a native Impeller crash (see
/// flutter/flutter#185506); a plain semi-transparent `Material` avoids it
/// entirely while still reading clearly over video content.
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
