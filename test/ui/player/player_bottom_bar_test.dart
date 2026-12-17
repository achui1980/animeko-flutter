// test/ui/player/player_bottom_bar_test.dart
import 'dart:ui' show PointerDeviceKind;

import 'package:animeko_flutter/ui/download/download_badge_button.dart';
import 'package:animeko_flutter/ui/player/player_bottom_bar.dart';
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
    DownloadButtonState downloadState = DownloadButtonState.idle,
    int downloadActiveCount = 0,
    VoidCallback? onDownloadTap,
    VoidCallback? onLineSwitch,
    VoidCallback? onDrawerToggle,
    VoidCallback? onFullscreenToggle,
    bool isFullscreen = false,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: PlayerBottomBar(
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
          downloadState: downloadState,
          downloadActiveCount: downloadActiveCount,
          onDownloadTap: onDownloadTap ?? () {},
          onLineSwitch: onLineSwitch,
          onDrawerToggle: onDrawerToggle ?? () {},
          onFullscreenToggle: onFullscreenToggle ?? () {},
          isFullscreen: isFullscreen,
        ),
      ),
    );
  }

  testWidgets('shows play icon when paused and pause icon when playing', (
    tester,
  ) async {
    await tester.pumpWidget(buildBar(isPlaying: false));
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(buildBar(isPlaying: true));
    expect(find.byIcon(Icons.pause), findsOneWidget);
  });

  testWidgets('tapping play/pause invokes onPlayPause', (tester) async {
    var tapped = false;
    await tester.pumpWidget(buildBar(onPlayPause: () => tapped = true));

    await tester.tap(find.byIcon(Icons.play_arrow));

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

  testWidgets('selecting a speed from the popup invokes onSpeedSelected', (
    tester,
  ) async {
    double? selectedSpeed;
    await tester.pumpWidget(
      buildBar(currentSpeed: 1.0, onSpeedSelected: (v) => selectedSpeed = v),
    );

    expect(find.text('1.0x'), findsOneWidget);

    await tester.tap(find.text('1.0x'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2.0x').last);
    await tester.pumpAndSettle();

    expect(selectedSpeed, 2.0);
  });

  testWidgets('shows the line-switch icon when onLineSwitch is provided', (
    tester,
  ) async {
    await tester.pumpWidget(buildBar(onLineSwitch: () {}));

    expect(find.byIcon(Icons.alt_route), findsOneWidget);
  });

  testWidgets('tapping the line-switch icon invokes onLineSwitch', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(buildBar(onLineSwitch: () => tapped = true));

    await tester.tap(find.byIcon(Icons.alt_route));

    expect(tapped, isTrue);
  });

  testWidgets('line-switch icon button is disabled when onLineSwitch is null', (
    tester,
  ) async {
    await tester.pumpWidget(buildBar());

    final button = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.alt_route),
        matching: find.byType(IconButton),
      ),
    );

    expect(button.onPressed, isNull);
  });

  testWidgets('tapping the drawer icon invokes onDrawerToggle', (tester) async {
    var tapped = false;
    await tester.pumpWidget(buildBar(onDrawerToggle: () => tapped = true));

    await tester.tap(find.byIcon(Icons.playlist_play));

    expect(tapped, isTrue);
  });

  testWidgets(
    'shows fullscreen icon when not fullscreen and fullscreen_exit when fullscreen',
    (tester) async {
      await tester.pumpWidget(buildBar(isFullscreen: false));
      expect(find.byIcon(Icons.fullscreen), findsOneWidget);

      await tester.pumpWidget(buildBar(isFullscreen: true));
      expect(find.byIcon(Icons.fullscreen_exit), findsOneWidget);
    },
  );

  testWidgets('tapping the fullscreen icon invokes onFullscreenToggle', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(buildBar(onFullscreenToggle: () => tapped = true));

    await tester.tap(find.byIcon(Icons.fullscreen));

    expect(tapped, isTrue);
  });

  testWidgets('shows the download icon for the given state', (tester) async {
    await tester.pumpWidget(
      buildBar(downloadState: DownloadButtonState.downloading),
    );

    expect(find.byIcon(Icons.downloading), findsOneWidget);
  });

  testWidgets('tapping the download button invokes onDownloadTap', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(buildBar(onDownloadTap: () => tapped = true));

    await tester.tap(find.byTooltip('下载'));

    expect(tapped, isTrue);
  });

  testWidgets('shows the active-download badge count', (tester) async {
    await tester.pumpWidget(buildBar(downloadActiveCount: 2));

    expect(find.text('2'), findsOneWidget);
  });

  testWidgets(
    'previous/next episode buttons disable when null and invoke callbacks when enabled',
    (tester) async {
      await tester.pumpWidget(buildBar());
      final prevDisabled = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.skip_previous_rounded),
          matching: find.byType(IconButton),
        ),
      );
      final nextDisabled = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.skip_next_rounded),
          matching: find.byType(IconButton),
        ),
      );
      expect(prevDisabled.onPressed, isNull);
      expect(nextDisabled.onPressed, isNull);

      var prevTapped = false;
      var nextTapped = false;
      await tester.pumpWidget(
        buildBar(
          onPreviousEpisode: () => prevTapped = true,
          onNextEpisode: () => nextTapped = true,
        ),
      );

      await tester.tap(find.byIcon(Icons.skip_previous_rounded));
      await tester.tap(find.byIcon(Icons.skip_next_rounded));
      expect(prevTapped, isTrue);
      expect(nextTapped, isTrue);
    },
  );

  testWidgets(
    'skip intro +85s, subtitle/audio, and video fit buttons invoke callbacks',
    (tester) async {
      var skipTapped = false;
      var trackTapped = false;
      var fitTapped = false;

      await tester.pumpWidget(
        buildBar(
          onSkipIntro: () => skipTapped = true,
          onTrackSwitch: () => trackTapped = true,
          videoFit: BoxFit.contain,
          onVideoFitToggle: () => fitTapped = true,
        ),
      );

      await tester.tap(find.byKey(const Key('skip-intro-button')));
      await tester.tap(find.byIcon(Icons.subtitles_outlined));
      await tester.tap(find.byKey(const Key('video-fit-button')));

      expect(skipTapped, isTrue);
      expect(trackTapped, isTrue);
      expect(fitTapped, isTrue);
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
    'renders without RenderFlex overflow on both narrow (480x800) and wide (1280x800) viewports',
    (tester) async {
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final size in const [Size(480, 800), Size(1280, 800)]) {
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
            downloadState: DownloadButtonState.downloading,
            downloadActiveCount: 3,
            onLineSwitch: () {},
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'No overflow at $size');
      }
    },
  );
}
