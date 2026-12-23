// test/ui/player/skip_segment_overlay_pill_test.dart
import 'package:animeko_flutter/domain/play/skip_prompt_engine.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/ui/player/skip_segment_overlay_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const opSegment = SkipSegment(
    id: 'op-1',
    kind: SkipSegmentKind.opening,
    source: SkipSegmentSource.mpvChapter,
    start: Duration(seconds: 30),
    end: Duration(seconds: 120),
    canAutoSkip: true,
  );

  testWidgets(
    'renders active skip prompt pill and invokes skip & dismiss callbacks',
    (tester) async {
      var skipped = false;
      var dismissed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SkipSegmentOverlayPill(
              prompt: const ActiveSkipPrompt(
                segment: opSegment,
                action: SkipAction.seekTo(
                  Duration(seconds: 120),
                  label: '跳过片头',
                ),
                isVisible: true,
              ),
              onSkip: () => skipped = true,
              onDismiss: () => dismissed = true,
              onUndo: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);
      expect(find.text('跳过片头'), findsOneWidget);

      await tester.tap(find.text('跳过片头'));
      expect(skipped, isTrue);

      await tester.tap(find.byKey(const Key('skip-segment-dismiss')));
      expect(dismissed, isTrue);
    },
  );

  testWidgets('renders undo banner pill and invokes onUndo', (tester) async {
    var undone = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SkipSegmentOverlayPill(
            undoBanner: UndoSkipBanner(
              segment: opSegment,
              originPosition: const Duration(seconds: 31),
              expiresAt: DateTime.utc(2026, 12, 23, 12, 5),
            ),
            onSkip: () {},
            onDismiss: () {},
            onUndo: () => undone = true,
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);
    expect(find.text('已自动跳过片头'), findsOneWidget);

    await tester.tap(find.byKey(const Key('skip-undo-button')));
    expect(undone, isTrue);
  });

  testWidgets(
    'hides when prompt is invisible or null and prioritizes undoBanner over prompt',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SkipSegmentOverlayPill(
              prompt: const ActiveSkipPrompt(
                segment: opSegment,
                action: SkipAction.seekTo(
                  Duration(seconds: 120),
                  label: '跳过片头',
                ),
                isVisible: false,
              ),
              onSkip: () {},
              onDismiss: () {},
              onUndo: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('skip-segment-pill')), findsNothing);
      expect(find.byKey(const Key('skip-undo-pill')), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SkipSegmentOverlayPill(
              prompt: const ActiveSkipPrompt(
                segment: opSegment,
                action: SkipAction.seekTo(
                  Duration(seconds: 120),
                  label: '跳过片头',
                ),
                isVisible: true,
              ),
              undoBanner: UndoSkipBanner(
                segment: opSegment,
                originPosition: const Duration(seconds: 31),
                expiresAt: DateTime.utc(2026, 12, 23, 12, 5),
              ),
              onSkip: () {},
              onDismiss: () {},
              onUndo: () {},
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);
      expect(find.byKey(const Key('skip-segment-pill')), findsNothing);
    },
  );
}
