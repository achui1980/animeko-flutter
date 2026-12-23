// test/domain/play/skip_prompt_engine_test.dart
import 'package:animeko_flutter/domain/play/skip_prompt_engine.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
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
  const edSegment = SkipSegment(
    id: 'ed-1',
    kind: SkipSegmentKind.ending,
    source: SkipSegmentSource.mpvChapter,
    start: Duration(seconds: 1320),
    end: Duration(seconds: 1410),
    canAutoSkip: true,
  );
  const plan = EpisodeSkipPlan(segments: [opSegment, edSegment]);
  const fullDuration = Duration(seconds: 1420);

  test(
    'manual mode shows pill for 8s on entry, hides, and re-shows when controlsVisible',
    () {
      var clock = DateTime.utc(2026, 12, 23, 12, 0, 0);
      final engine = SkipPromptEngine(now: () => clock);

      final onEntry = engine.onPositionTick(
        position: const Duration(seconds: 31),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(onEntry.immediateCommand, isNull);
      expect(onEntry.prompt?.isVisible, isTrue);
      expect(onEntry.prompt?.action.label, '跳过片头');

      // 9 seconds later with controls hidden -> auto-hides.
      clock = clock.add(const Duration(seconds: 9));
      final after8s = engine.onPositionTick(
        position: const Duration(seconds: 40),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(after8s.prompt?.isVisible, isFalse);

      // Bringing controls back up reveals the prompt pill again.
      final controlsShown = engine.onPositionTick(
        position: const Duration(seconds: 41),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(controlsShown.prompt?.isVisible, isTrue);

      // Dismissing hides it for the rest of the episode even with controls visible.
      engine.dismiss(opSegment.id);
      final afterDismiss = engine.onPositionTick(
        position: const Duration(seconds: 42),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(afterDismiss.prompt, isNull);
    },
  );

  test(
    'auto-skip fires on natural entry, emits 5s undo banner, and undo prevents re-skip',
    () {
      var clock = DateTime.utc(2026, 12, 23, 12, 0, 0);
      final engine = SkipPromptEngine(now: () => clock);

      // Tick just before OP.
      engine.onPositionTick(
        position: const Duration(seconds: 29),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );

      // Natural tick into [30s, 34s].
      final triggered = engine.onPositionTick(
        position: const Duration(seconds: 30, milliseconds: 500),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(triggered.immediateCommand?.type, SkipActionType.seekTo);
      expect(
        triggered.immediateCommand?.targetPosition,
        const Duration(seconds: 120),
      );
      expect(triggered.undoBanner?.message, '已自动跳过片头');

      // Undo restores origin position and suppresses re-triggering.
      final undoCmd = engine.undo();
      expect(
        undoCmd?.targetPosition,
        const Duration(seconds: 30, milliseconds: 500),
      );

      final replayTick = engine.onPositionTick(
        position: const Duration(seconds: 31),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(replayTick.immediateCommand, isNull);
      expect(replayTick.prompt, isNull);
      expect(replayTick.undoBanner, isNull);
    },
  );

  test(
    'manual seek into middle of OP suppresses auto-skip while keeping manual prompt',
    () {
      final engine = SkipPromptEngine(now: () => DateTime.utc(2026, 12, 23));

      engine.onPositionTick(
        position: const Duration(seconds: 5),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );

      engine.onUserSeek(const Duration(seconds: 60));
      final afterSeek = engine.onPositionTick(
        position: const Duration(seconds: 60),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );

      expect(afterSeek.immediateCommand, isNull);
      expect(afterSeek.prompt?.isVisible, isTrue);
    },
  );

  test('casting suppresses auto-skip and ED auto-skip respects autoPlayNext', () {
    final engine = SkipPromptEngine(now: () => DateTime.utc(2026, 12, 23));

    // Casting active -> manual pill only, no immediateCommand.
    final castingTick = engine.onPositionTick(
      position: const Duration(seconds: 30),
      duration: fullDuration,
      plan: plan,
      autoSkipOp: true,
      autoSkipEd: true,
      autoPlayNext: true,
      hasNextEpisode: true,
      isCasting: true,
      controlsVisible: false,
    );
    expect(castingTick.immediateCommand, isNull);
    expect(castingTick.prompt?.isVisible, isTrue);

    // ED auto-skip with autoPlayNext = false seeks to ending.end instead of nextEpisode.
    engine.reset();
    engine.onPositionTick(
      position: const Duration(seconds: 1319),
      duration: fullDuration,
      plan: plan,
      autoSkipOp: false,
      autoSkipEd: true,
      autoPlayNext: false,
      hasNextEpisode: true,
      isCasting: false,
      controlsVisible: false,
    );
    final edTick = engine.onPositionTick(
      position: const Duration(seconds: 1320),
      duration: fullDuration,
      plan: plan,
      autoSkipOp: false,
      autoSkipEd: true,
      autoPlayNext: false,
      hasNextEpisode: true,
      isCasting: false,
      controlsVisible: false,
    );
    expect(edTick.immediateCommand?.type, SkipActionType.seekTo);
    expect(
      edTick.immediateCommand?.targetPosition,
      const Duration(seconds: 1410),
    );
  });

  test(
    'ED auto-skip advances to nextEpisode when autoPlayNext is true and undo banner expires after 5s',
    () {
      var clock = DateTime.utc(2026, 12, 23, 12, 0, 0);
      final engine = SkipPromptEngine(now: () => clock);

      engine.onPositionTick(
        position: const Duration(seconds: 1319),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: true,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );

      final edTick = engine.onPositionTick(
        position: const Duration(seconds: 1321),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: true,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(edTick.immediateCommand?.type, SkipActionType.nextEpisode);
      expect(edTick.immediateCommand?.label, '跳过片尾 · 下一集');
      expect(edTick.undoBanner?.message, '已自动跳过片尾');
      expect(
        edTick.undoBanner?.expiresAt,
        DateTime.utc(2026, 12, 23, 12, 0, 5),
      );

      // Still active at +4s outside segment (e.g. after seeking past segment).
      clock = clock.add(const Duration(seconds: 4));
      final beforeExpiry = engine.onPositionTick(
        position: const Duration(seconds: 1415),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: true,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(beforeExpiry.undoBanner, isNotNull);

      // Expires at +5s.
      clock = clock.add(const Duration(seconds: 1));
      final atExpiry = engine.onPositionTick(
        position: const Duration(seconds: 1416),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: false,
        autoSkipEd: true,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(atExpiry.undoBanner, isNull);
      expect(engine.undo(), isNull);
    },
  );

  test(
    'suppresses auto-skip when canAutoSkip is false, on user seek into head window, or on second entry until reset',
    () {
      var clock = DateTime.utc(2026, 12, 23, 12, 0, 0);
      final engine = SkipPromptEngine(now: () => clock);

      // 1. canAutoSkip = false -> manual prompt only.
      const driftedPlan = EpisodeSkipPlan(
        segments: [
          SkipSegment(
            id: 'op-drifted',
            kind: SkipSegmentKind.opening,
            source: SkipSegmentSource.aniskip,
            start: Duration(seconds: 30),
            end: Duration(seconds: 120),
            canAutoSkip: false,
          ),
        ],
      );
      final driftedTick = engine.onPositionTick(
        position: const Duration(seconds: 30),
        duration: fullDuration,
        plan: driftedPlan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(driftedTick.immediateCommand, isNull);
      expect(driftedTick.prompt?.isVisible, isTrue);

      // 2. Explicit user seek directly into head window [30s, 34s] -> manual prompt only.
      engine.reset();
      engine.onPositionTick(
        position: const Duration(seconds: 28),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      engine.onUserSeek(const Duration(seconds: 31));
      final seekIntoHead = engine.onPositionTick(
        position: const Duration(seconds: 31),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(seekIntoHead.immediateCommand, isNull);
      expect(seekIntoHead.prompt?.isVisible, isTrue);

      // 3. Once auto-skipped, seeking back before OP and re-entering naturally does not loop, until reset().
      engine.reset();
      final firstAuto = engine.onPositionTick(
        position: const Duration(seconds: 30),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(firstAuto.immediateCommand, isNotNull);

      clock = clock.add(const Duration(seconds: 10));
      engine.onUserSeek(const Duration(seconds: 25));
      engine.onPositionTick(
        position: const Duration(seconds: 25),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      final secondNaturalEntry = engine.onPositionTick(
        position: const Duration(seconds: 30),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(secondNaturalEntry.immediateCommand, isNull);
      expect(secondNaturalEntry.prompt?.isVisible, isTrue);

      // After reset() (next episode), auto-skip is armed again.
      engine.reset();
      final nextEpisodeEntry = engine.onPositionTick(
        position: const Duration(seconds: 30),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(nextEpisodeEntry.immediateCommand, isNotNull);
    },
  );

  test(
    'enforces 3s tail buffer, ignores recap/too-short segments, and supports value equality',
    () {
      final clock = DateTime.utc(2026, 12, 23, 12, 0, 0);
      final engine = SkipPromptEngine(now: () => clock);

      const customPlan = EpisodeSkipPlan(
        segments: [
          SkipSegment(
            id: 'recap-1',
            kind: SkipSegmentKind.recap,
            source: SkipSegmentSource.mpvChapter,
            start: Duration(seconds: 0),
            end: Duration(seconds: 25),
            canAutoSkip: true,
          ),
          SkipSegment(
            id: 'tiny-op',
            kind: SkipSegmentKind.opening,
            source: SkipSegmentSource.mpvChapter,
            start: Duration(seconds: 25),
            end: Duration(seconds: 28),
            canAutoSkip: true,
          ),
          opSegment,
        ],
      );

      // Recap is ignored by floating prompt engine.
      final recapTick = engine.onPositionTick(
        position: const Duration(seconds: 5),
        duration: fullDuration,
        plan: customPlan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(recapTick.prompt, isNull);

      // 3s segment (activeEnd <= start) is ignored.
      final tinyTick = engine.onPositionTick(
        position: const Duration(seconds: 26),
        duration: fullDuration,
        plan: customPlan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(tinyTick.prompt, isNull);

      // Just before 3s tail buffer (116.9s < 117s) -> active; at 117s -> suppressed.
      final beforeTail = engine.onPositionTick(
        position: const Duration(seconds: 116, milliseconds: 900),
        duration: fullDuration,
        plan: customPlan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(beforeTail.prompt, isNotNull);

      final inTail = engine.onPositionTick(
        position: const Duration(seconds: 117),
        duration: fullDuration,
        plan: customPlan,
        autoSkipOp: false,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: true,
      );
      expect(inTail.prompt, isNull);

      // Value equality checks.
      const action = SkipAction.seekTo(Duration(seconds: 120), label: '跳过片头');
      const promptA = ActiveSkipPrompt(
        segment: opSegment,
        action: action,
        isVisible: true,
      );
      const promptB = ActiveSkipPrompt(
        segment: opSegment,
        action: action,
        isVisible: true,
      );
      expect(promptA, equals(promptB));
      expect(promptA.hashCode, equals(promptB.hashCode));

      final bannerA = UndoSkipBanner(
        segment: opSegment,
        originPosition: const Duration(seconds: 30),
        expiresAt: clock,
      );
      final bannerB = UndoSkipBanner(
        segment: opSegment,
        originPosition: const Duration(seconds: 30),
        expiresAt: clock,
      );
      expect(bannerA, equals(bannerB));
      expect(bannerA.hashCode, equals(bannerB.hashCode));
    },
  );

  test(
    'suppresses auto-skip when onUserSeek lands in OP head window before plan segments arrive, and expireUndoBanner clears undo state without ticks',
    () {
      var clock = DateTime.utc(2026, 12, 23, 12, 0, 0);
      final engine = SkipPromptEngine(now: () => clock);

      // Programmatic resume seek to 32s occurs while plan is still empty.
      engine.onUserSeek(const Duration(seconds: 32));
      final tickBeforePlan = engine.onPositionTick(
        position: const Duration(seconds: 32),
        duration: Duration.zero,
        plan: const EpisodeSkipPlan(),
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(tickBeforePlan.immediateCommand, isNull);

      // Chapters/Aniskip resolve 300ms later while position is 32.3s (inside [30s, 34s]).
      final tickAfterPlan = engine.onPositionTick(
        position: const Duration(seconds: 32, milliseconds: 300),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(tickAfterPlan.immediateCommand, isNull);
      expect(tickAfterPlan.prompt?.isVisible, isTrue);

      // Trigger an auto-skip on a fresh reset and verify expireUndoBanner clears undo immediately.
      engine.reset();
      final autoOut = engine.onPositionTick(
        position: const Duration(seconds: 30),
        duration: fullDuration,
        plan: plan,
        autoSkipOp: true,
        autoSkipEd: false,
        autoPlayNext: true,
        hasNextEpisode: true,
        isCasting: false,
        controlsVisible: false,
      );
      expect(autoOut.undoBanner, isNotNull);

      engine.expireUndoBanner(autoOut.undoBanner);
      expect(engine.undo(), isNull);
    },
  );
}
