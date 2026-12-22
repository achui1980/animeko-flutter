import 'dart:ui';

import 'package:animeko_flutter/ui/player/mini_player_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildSubject({
    String title = '葬送的芙莉莲 · 第01集',
    bool isPlaying = true,
    Duration position = const Duration(minutes: 6),
    Duration duration = const Duration(minutes: 24),
    VoidCallback? onTogglePlayPause,
    VoidCallback? onNextEpisode,
    VoidCallback? onExitMiniPlayer,
    VoidCallback? onClosePlayer,
    VoidCallback? onDragStart,
    Size size = const Size(420, 236),
  }) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: size.width,
          height: size.height,
          child: MiniPlayerOverlay(
            title: title,
            isPlaying: isPlaying,
            position: position,
            duration: duration,
            onTogglePlayPause: onTogglePlayPause ?? () {},
            onNextEpisode: onNextEpisode,
            onExitMiniPlayer: onExitMiniPlayer ?? () {},
            onClosePlayer: onClosePlayer ?? () {},
            onDragStart: onDragStart,
          ),
        ),
      ),
    );
  }

  group('MiniPlayerOverlay', () {
    testWidgets(
      'starts with controls faded out while keeping 3px bottom progress indicator visible',
      (tester) async {
        await tester.pumpWidget(
          buildSubject(
            position: const Duration(minutes: 6),
            duration: const Duration(minutes: 24),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('mini-player-overlay')), findsOneWidget);

        final progressFinder = find.byType(LinearProgressIndicator);
        expect(progressFinder, findsOneWidget);
        final progress = tester.widget<LinearProgressIndicator>(progressFinder);
        expect(progress.value, closeTo(0.25, 0.001));

        final progressBox = tester.getSize(progressFinder);
        expect(progressBox.height, 3.0);

        final animatedOpacity = tester.widget<AnimatedOpacity>(
          find.descendant(
            of: find.byKey(const Key('mini-player-overlay')),
            matching: find.byType(AnimatedOpacity),
          ),
        );
        expect(animatedOpacity.opacity, 0.0);
      },
    );

    testWidgets(
      'clamps progress safely and settles cleanly when duration is zero',
      (tester) async {
        await tester.pumpWidget(
          buildSubject(
            position: const Duration(seconds: 10),
            duration: Duration.zero,
          ),
        );
        await tester.pumpAndSettle();

        final progress = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(progress.value, 0.0);
      },
    );

    testWidgets(
      'hovering via MouseRegion reveals controls and exiting hides them',
      (tester) async {
        await tester.pumpWidget(buildSubject(onNextEpisode: () {}));

        final gesture = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await gesture.addPointer(location: const Offset(600, 600));
        addTearDown(gesture.removePointer);

        // Move into the 420x236 mini-player area.
        await gesture.moveTo(const Offset(100, 100));
        await tester.pumpAndSettle();

        AnimatedOpacity controlsOpacity() => tester.widget<AnimatedOpacity>(
          find.descendant(
            of: find.byKey(const Key('mini-player-overlay')),
            matching: find.byType(AnimatedOpacity),
          ),
        );

        expect(controlsOpacity().opacity, 1.0);
        expect(find.text('葬送的芙莉莲 · 第01集'), findsOneWidget);
        expect(
          find.byKey(const Key('mini-player-restore-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('mini-player-close-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('mini-player-play-pause-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('mini-player-next-button')),
          findsOneWidget,
        );

        // Verify required tooltips.
        expect(find.byTooltip('退出小窗'), findsOneWidget);
        expect(find.byTooltip('关闭播放'), findsOneWidget);

        // Move outside -> fades back out.
        await gesture.moveTo(const Offset(600, 600));
        await tester.pumpAndSettle();
        expect(controlsOpacity().opacity, 0.0);
      },
    );

    testWidgets(
      'tap reveals controls and fires play/pause, next, restore, and close callbacks',
      (tester) async {
        var playPauseCount = 0;
        var nextCount = 0;
        var restoreCount = 0;
        var closeCount = 0;

        await tester.pumpWidget(
          buildSubject(
            isPlaying: false,
            onTogglePlayPause: () => playPauseCount++,
            onNextEpisode: () => nextCount++,
            onExitMiniPlayer: () => restoreCount++,
            onClosePlayer: () => closeCount++,
          ),
        );

        // Tap overlay background to reveal HUD.
        await tester.tap(find.byKey(const Key('mini-player-overlay')));
        await tester.pumpAndSettle();

        // When paused, play icon is shown.
        expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('mini-player-play-pause-button')),
        );
        expect(playPauseCount, 1);

        await tester.tap(find.byKey(const Key('mini-player-next-button')));
        expect(nextCount, 1);

        await tester.tap(find.byKey(const Key('mini-player-restore-button')));
        expect(restoreCount, 1);

        await tester.tap(find.byKey(const Key('mini-player-close-button')));
        expect(closeCount, 1);
      },
    );

    testWidgets(
      'omits next button when onNextEpisode is null and shows pause icon when playing',
      (tester) async {
        await tester.pumpWidget(
          buildSubject(isPlaying: true, onNextEpisode: null),
        );

        await tester.tap(find.byKey(const Key('mini-player-overlay')));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
        expect(find.byKey(const Key('mini-player-next-button')), findsNothing);
      },
    );

    testWidgets(
      'dragging background or top title bar invokes onDragStart callback even when HUD is visible',
      (tester) async {
        var dragStarted = 0;

        await tester.pumpWidget(buildSubject(onDragStart: () => dragStarted++));

        // Drag while HUD is hidden.
        await tester.drag(
          find.byKey(const Key('mini-player-overlay')),
          const Offset(40, 30),
        );
        await tester.pumpAndSettle();
        expect(dragStarted, 1);

        // Reveal HUD and drag from the top title text area.
        await tester.tap(find.byKey(const Key('mini-player-overlay')));
        await tester.pumpAndSettle();

        await tester.dragFrom(const Offset(40, 18), const Offset(50, 20));
        await tester.pumpAndSettle();
        expect(dragStarted, 2);
      },
    );

    testWidgets(
      'renders cleanly without overflow down to minimum 280x158 size with long title',
      (tester) async {
        await tester.pumpWidget(
          buildSubject(
            size: const Size(280, 158),
            title: '葬送的芙莉莲 第二季 · 第12集 一个非常非常非常长用于验证窄小窗不溢出的标题',
            onNextEpisode: () {},
          ),
        );

        await tester.tap(find.byKey(const Key('mini-player-overlay')));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      },
    );
  });
}
