// test/ui/player/player_bottom_bar_test.dart
import 'dart:ui' show PointerDeviceKind;

import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/ui/download/download_badge_button.dart';
import 'package:animeko_flutter/ui/player/player_bottom_bar.dart';
import 'package:animeko_flutter/ui/player/skip_segment_slider_track.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildBar({
    bool isPlaying = false,
    Duration position = Duration.zero,
    Duration duration = const Duration(minutes: 10),
    VoidCallback? onPlayPause,
    VoidCallback? onPreviousEpisode,
    VoidCallback? onNextEpisode,
    VoidCallback? onSkipIntro,
    ValueChanged<Duration>? onSeek,
    double currentSpeed = 1.0,
    ValueChanged<double>? onSpeedSelected,
    VoidCallback? onTrackSwitch,
    bool showVolumeControl = true,
    double volume = 100.0,
    bool isMuted = false,
    VoidCallback? onToggleMute,
    ValueChanged<double>? onVolumeChanged,
    BoxFit videoFit = BoxFit.contain,
    VoidCallback? onVideoFitToggle,
    VoidCallback? onScreenshot,
    DownloadButtonState downloadState = DownloadButtonState.idle,
    int downloadActiveCount = 0,
    VoidCallback? onDownloadTap,
    VoidCallback? onLineSwitch,
    VoidCallback? onDrawerToggle,
    VoidCallback? onFullscreenToggle,
    bool isFullscreen = false,
    VoidCallback? onToggleMiniPlayer,
    bool isMiniPlayer = false,
    Anime4kPreset anime4kPreset = Anime4kPreset.off,
    VoidCallback? onAnime4kTap,
    List<SkipSegment> skipSegments = const [],
    String? skipIntroLabel,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: PlayerBottomBar(
            isPlaying: isPlaying,
            position: position,
            duration: duration,
            onPlayPause: onPlayPause ?? () {},
            onPreviousEpisode: onPreviousEpisode,
            onNextEpisode: onNextEpisode,
            onSkipIntro: onSkipIntro,
            onSeek: onSeek ?? (_) {},
            currentSpeed: currentSpeed,
            speedOptions: const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0],
            onSpeedSelected: onSpeedSelected ?? (_) {},
            onTrackSwitch: onTrackSwitch,
            showVolumeControl: showVolumeControl,
            volume: volume,
            isMuted: isMuted,
            onToggleMute: onToggleMute,
            onVolumeChanged: onVolumeChanged,
            videoFit: videoFit,
            onVideoFitToggle: onVideoFitToggle,
            onScreenshot: onScreenshot,
            downloadState: downloadState,
            downloadActiveCount: downloadActiveCount,
            onDownloadTap: onDownloadTap ?? () {},
            onLineSwitch: onLineSwitch,
            onDrawerToggle: onDrawerToggle ?? () {},
            onFullscreenToggle: onFullscreenToggle ?? () {},
            isFullscreen: isFullscreen,
            onToggleMiniPlayer: onToggleMiniPlayer,
            isMiniPlayer: isMiniPlayer,
            anime4kPreset: anime4kPreset,
            onAnime4kTap: onAnime4kTap,
            skipSegments: skipSegments,
            skipIntroLabel: skipIntroLabel,
          ),
        ),
      ),
    );
  }

  testWidgets('shows play icon when paused and pause icon when playing', (
    tester,
  ) async {
    await tester.pumpWidget(buildBar(isPlaying: false));
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await tester.pumpWidget(buildBar(isPlaying: true));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
  });

  testWidgets('tapping play/pause invokes onPlayPause', (tester) async {
    var tapped = false;
    await tester.pumpWidget(buildBar(onPlayPause: () => tapped = true));

    await tester.tap(find.byKey(const Key('play-pause-button')));

    expect(tapped, isTrue);
  });

  testWidgets('shows formatted position and duration labels', (tester) async {
    await tester.pumpWidget(
      buildBar(
        position: const Duration(minutes: 1, seconds: 5),
        duration: const Duration(minutes: 10),
      ),
    );

    expect(find.text('01:05'), findsOneWidget);
    expect(find.text('10:00'), findsOneWidget);
  });

  testWidgets('dragging the progress bar invokes onSeek', (tester) async {
    Duration? seekedTo;
    await tester.pumpWidget(
      buildBar(
        duration: const Duration(minutes: 10),
        onSeek: (value) => seekedTo = value,
      ),
    );

    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(50, 0));

    expect(seekedTo, isNotNull);
  });

  testWidgets('selecting a speed from the speed pill invokes onSpeedSelected', (
    tester,
  ) async {
    double? selectedSpeed;
    await tester.pumpWidget(
      buildBar(currentSpeed: 1.0, onSpeedSelected: (v) => selectedSpeed = v),
    );

    expect(find.text('1.0x'), findsOneWidget);

    await tester.tap(find.byKey(const Key('speed-pill-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2.0x').last);
    await tester.pumpAndSettle();

    expect(selectedSpeed, 2.0);
  });

  testWidgets(
    'hides line pill when single-line (onLineSwitch == null) and shows labeled pill when multi-line',
    (tester) async {
      await tester.pumpWidget(buildBar());
      expect(find.byKey(const Key('line-pill-button')), findsNothing);

      var tapped = false;
      await tester.pumpWidget(buildBar(onLineSwitch: () => tapped = true));
      expect(find.byKey(const Key('line-pill-button')), findsOneWidget);
      expect(find.text('线路'), findsOneWidget);

      await tester.tap(find.byKey(const Key('line-pill-button')));
      expect(tapped, isTrue);
    },
  );

  testWidgets('tapping labeled 选集 and 字幕 pills invoke callbacks', (
    tester,
  ) async {
    var drawerTapped = false;
    var trackTapped = false;
    await tester.pumpWidget(
      buildBar(
        onDrawerToggle: () => drawerTapped = true,
        onTrackSwitch: () => trackTapped = true,
      ),
    );

    expect(find.text('选集'), findsOneWidget);
    expect(find.text('字幕'), findsOneWidget);

    await tester.tap(find.byKey(const Key('drawer-pill-button')));
    await tester.tap(find.byKey(const Key('track-pill-button')));

    expect(drawerTapped, isTrue);
    expect(trackTapped, isTrue);
  });

  testWidgets(
    'more menu consolidates screenshot, video fit, and download actions with active download badge',
    (tester) async {
      var screenshotTapped = false;
      var fitTapped = false;
      var downloadTapped = false;

      await tester.pumpWidget(
        buildBar(
          videoFit: BoxFit.cover,
          onVideoFitToggle: () => fitTapped = true,
          onScreenshot: () => screenshotTapped = true,
          downloadState: DownloadButtonState.downloading,
          downloadActiveCount: 2,
          onDownloadTap: () => downloadTapped = true,
        ),
      );

      // Low-frequency buttons are NOT cluttering the main bar directly.
      expect(find.byIcon(Icons.camera_alt_outlined), findsNothing);
      expect(find.byKey(const Key('more-menu-download-badge')), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      // Open More menu -> tap Screenshot
      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pumpAndSettle();
      expect(find.text('截图保存'), findsOneWidget);
      expect(find.text('画面比例'), findsOneWidget);
      expect(find.text('铺满裁切'), findsOneWidget);
      expect(find.text('离线缓存'), findsOneWidget);
      expect(find.text('下载中 (2)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('more-action-screenshot')));
      await tester.pumpAndSettle();
      expect(screenshotTapped, isTrue);

      // Open More menu -> tap Video Fit
      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('more-action-video-fit')));
      await tester.pumpAndSettle();
      expect(fitTapped, isTrue);

      // Open More menu -> tap Offline Download
      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('more-action-download')));
      await tester.pumpAndSettle();
      expect(downloadTapped, isTrue);
    },
  );

  testWidgets(
    'shows fullscreen icon when not fullscreen and fullscreen_exit when fullscreen',
    (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        buildBar(isFullscreen: false, onFullscreenToggle: () => tapped = true),
      );
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);
      await tester.tap(find.byKey(const Key('fullscreen-button')));
      expect(tapped, isTrue);

      await tester.pumpWidget(buildBar(isFullscreen: true));
      expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
    },
  );

  testWidgets(
    'previous/next episode and skip intro +85s buttons invoke callbacks',
    (tester) async {
      var prevTapped = false;
      var nextTapped = false;
      var skipTapped = false;
      await tester.pumpWidget(
        buildBar(
          onPreviousEpisode: () => prevTapped = true,
          onNextEpisode: () => nextTapped = true,
          onSkipIntro: () => skipTapped = true,
        ),
      );

      await tester.tap(find.byIcon(Icons.skip_previous_rounded));
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      await tester.tap(find.byKey(const Key('skip-intro-button')));
      expect(prevTapped, isTrue);
      expect(nextTapped, isTrue);
      expect(skipTapped, isTrue);
    },
  );

  testWidgets('volume button toggles mute and hover reveals 0-100% slider', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var muteToggled = false;
    double? changedVolume;
    await tester.pumpWidget(
      buildBar(
        volume: 80.0,
        isMuted: false,
        onToggleMute: () => muteToggled = true,
        onVolumeChanged: (v) => changedVolume = v,
      ),
    );

    await tester.tap(find.byKey(const Key('volume-button')));
    expect(muteToggled, isTrue);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await tester.pump();
    await mouse.moveTo(
      tester.getCenter(find.byKey(const Key('volume-button'))),
    );
    await tester.pumpAndSettle();

    final volumeSlider = find.byKey(const Key('volume-slider'));
    expect(volumeSlider, findsOneWidget);
    await tester.drag(volumeSlider, const Offset(-30, 0));
    expect(changedVolume, isNotNull);
  });

  testWidgets(
    'renders without RenderFlex overflow on ultra-compact (380x800), narrow (480x800), and wide (1280x800) viewports',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final size in const [
        Size(380, 800),
        Size(480, 800),
        Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          buildBar(
            isPlaying: true,
            position: const Duration(minutes: 12, seconds: 34),
            duration: const Duration(minutes: 24, seconds: 0),
            onPreviousEpisode: () {},
            onNextEpisode: () {},
            onSkipIntro: () {},
            onTrackSwitch: () {},
            showVolumeControl: true,
            volume: 75.0,
            onToggleMute: () {},
            onVolumeChanged: (_) {},
            videoFit: BoxFit.cover,
            onVideoFitToggle: () {},
            onScreenshot: () {},
            downloadState: DownloadButtonState.downloading,
            downloadActiveCount: 3,
            onLineSwitch: () {},
            onToggleMiniPlayer: () {},
            anime4kPreset: Anime4kPreset.balanced,
            onAnime4kTap: () {},
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'No overflow at $size');
      }
    },
  );

  testWidgets(
    'renders mini-player button next to fullscreen when onToggleMiniPlayer is provided',
    (tester) async {
      await tester.pumpWidget(buildBar());
      expect(find.byKey(const Key('mini-player-button')), findsNothing);

      var miniToggled = false;
      await tester.pumpWidget(
        buildBar(onToggleMiniPlayer: () => miniToggled = true),
      );

      final miniButton = find.byKey(const Key('mini-player-button'));
      expect(miniButton, findsOneWidget);
      expect(find.byIcon(Icons.picture_in_picture_alt_rounded), findsOneWidget);
      expect(find.byTooltip('小窗置顶 (P)'), findsOneWidget);

      await tester.tap(miniButton);
      expect(miniToggled, isTrue);
    },
  );

  testWidgets(
    'more menu displays Anime4K action with preset badge when onAnime4kTap is provided',
    (tester) async {
      await tester.pumpWidget(buildBar());
      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('more-action-anime4k')), findsNothing);

      await tester.tapAt(Offset.zero);
      await tester.pumpAndSettle();

      var anime4kTapped = false;
      await tester.pumpWidget(
        buildBar(
          anime4kPreset: Anime4kPreset.balanced,
          onAnime4kTap: () => anime4kTapped = true,
        ),
      );

      await tester.tap(find.byKey(const Key('player-more-menu-button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('more-action-anime4k')), findsOneWidget);
      expect(find.byIcon(Icons.auto_awesome_rounded), findsOneWidget);
      expect(find.text('Anime4K 超分'), findsOneWidget);
      expect(find.text(Anime4kPreset.balanced.label), findsOneWidget);

      await tester.tap(find.byKey(const Key('more-action-anime4k')));
      await tester.pumpAndSettle();
      expect(anime4kTapped, isTrue);
    },
  );

  testWidgets('wires SkipSegmentSliderTrackShape and custom skipIntroLabel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      buildBar(
        duration: const Duration(minutes: 24),
        onSkipIntro: () {},
        skipIntroLabel: '跳过片头',
        skipSegments: const [
          SkipSegment(
            id: 'op',
            kind: SkipSegmentKind.opening,
            source: SkipSegmentSource.mpvChapter,
            start: Duration(seconds: 30),
            end: Duration(seconds: 120),
            canAutoSkip: true,
          ),
          SkipSegment(
            id: 'ed',
            kind: SkipSegmentKind.ending,
            source: SkipSegmentSource.aniskip,
            start: Duration(seconds: 1310),
            end: Duration(seconds: 1400),
            canAutoSkip: true,
          ),
        ],
      ),
    );

    expect(find.text('跳过片头'), findsOneWidget);
    expect(find.byTooltip('跳过片头 (S)'), findsOneWidget);
    final sliderTheme = tester.widget<SliderTheme>(
      find.byType(SliderTheme).last,
    );
    expect(sliderTheme.data.trackShape, isA<SkipSegmentSliderTrackShape>());
  });

  testWidgets(
    'derives compact skipIntroLabel for dynamic +Ns and chapter 跳过片头 labels',
    (tester) async {
      tester.view.physicalSize = const Size(480, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildBar(onSkipIntro: () {}, skipIntroLabel: '跳过片头 +90s'),
      );
      expect(find.text('+90s'), findsOneWidget);
      expect(find.byTooltip('跳过片头 +90s (S)'), findsOneWidget);

      await tester.pumpWidget(
        buildBar(onSkipIntro: () {}, skipIntroLabel: '跳过片头'),
      );
      expect(find.text('跳过'), findsOneWidget);
      expect(find.byTooltip('跳过片头 (S)'), findsOneWidget);
    },
  );
}
