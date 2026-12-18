// test/ui/player/cast_placeholder_test.dart
import 'package:animeko_flutter/ui/player/cast_placeholder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildPlaceholder({
    String deviceName = '客厅电视',
    bool isPlaying = false,
    Duration position = Duration.zero,
    Duration duration = const Duration(minutes: 10),
    VoidCallback? onPlayPause,
    VoidCallback? onPreviousEpisode,
    VoidCallback? onNextEpisode,
    VoidCallback? onOpenEpisodes,
    ValueChanged<Duration>? onSeek,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: CastPlaceholder(
          deviceName: deviceName,
          isPlaying: isPlaying,
          position: position,
          duration: duration,
          onPlayPause: onPlayPause ?? () {},
          onPreviousEpisode: onPreviousEpisode,
          onNextEpisode: onNextEpisode,
          onOpenEpisodes: onOpenEpisodes,
          onSeek: onSeek ?? (_) {},
        ),
      ),
    );
  }

  testWidgets('shows casting-to-device message and disconnect guidance', (
    tester,
  ) async {
    await tester.pumpWidget(buildPlaceholder(deviceName: '客厅电视'));
    expect(find.text('正在投屏到 客厅电视'), findsOneWidget);
    expect(find.textContaining('右上角'), findsOneWidget);
  });

  testWidgets('shows play icon when paused and pause icon when playing', (
    tester,
  ) async {
    await tester.pumpWidget(buildPlaceholder(isPlaying: false));
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);

    await tester.pumpWidget(buildPlaceholder(isPlaying: true));
    expect(find.byIcon(Icons.pause), findsOneWidget);
  });

  testWidgets('tapping play/pause, prev/next, and episodes invoke callbacks', (
    tester,
  ) async {
    var playTapped = false;
    var prevTapped = false;
    var nextTapped = false;
    var episodesTapped = false;
    await tester.pumpWidget(
      buildPlaceholder(
        onPlayPause: () => playTapped = true,
        onPreviousEpisode: () => prevTapped = true,
        onNextEpisode: () => nextTapped = true,
        onOpenEpisodes: () => episodesTapped = true,
      ),
    );

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.tap(find.byIcon(Icons.skip_previous_rounded));
    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    await tester.tap(find.text('选集 / 换源'));

    expect(playTapped, isTrue);
    expect(prevTapped, isTrue);
    expect(nextTapped, isTrue);
    expect(episodesTapped, isTrue);
  });

  testWidgets('dragging the progress bar invokes onSeek', (tester) async {
    Duration? seekedTo;
    await tester.pumpWidget(
      buildPlaceholder(
        duration: const Duration(minutes: 10),
        onSeek: (value) => seekedTo = value,
      ),
    );

    final slider = find.byType(Slider);
    await tester.drag(slider, const Offset(50, 0));

    expect(seekedTo, isNotNull);
  });

  testWidgets('disables the progress bar when duration is not yet known', (
    tester,
  ) async {
    Duration? seekedTo;
    await tester.pumpWidget(
      buildPlaceholder(
        duration: Duration.zero,
        onSeek: (value) => seekedTo = value,
      ),
    );

    final sliderWidget = tester.widget<Slider>(find.byType(Slider));
    expect(sliderWidget.onChanged, isNull);
    expect(sliderWidget.value, 0);
    expect(sliderWidget.max, 1);

    await tester.drag(find.byType(Slider), const Offset(50, 0));
    expect(seekedTo, isNull);
  });

  testWidgets('renders formatted current position and duration label', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildPlaceholder(
        position: const Duration(minutes: 2, seconds: 5),
        duration: const Duration(minutes: 24, seconds: 10),
      ),
    );

    expect(find.text('02:05 / 24:10'), findsOneWidget);
  });
}
