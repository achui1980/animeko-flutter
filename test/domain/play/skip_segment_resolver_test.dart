// test/domain/play/skip_segment_resolver_test.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/play/skip_segment_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SkipSegmentResolver.resolve', () {
    test(
      'prefers L1 mpv chapters per kind and fills missing ED from L2 Aniskip',
      () {
        const chapters = [
          ParsedMpvChapter(
            index: 0,
            title: 'OP',
            start: Duration(seconds: 30),
            end: Duration(seconds: 120),
            kind: MpvChapterKind.opening,
          ),
          ParsedMpvChapter(
            index: 1,
            title: 'Main',
            start: Duration(seconds: 120),
            end: Duration(seconds: 1420),
            kind: MpvChapterKind.story,
          ),
        ];
        const cloud = [
          CloudSkipInterval(
            id: 'cloud-op',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 32),
            end: Duration(seconds: 122),
            episodeLengthSec: 1420,
          ),
          CloudSkipInterval(
            id: 'cloud-ed',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1310),
            end: Duration(seconds: 1400),
            episodeLengthSec: 1420,
          ),
        ];

        final plan = SkipSegmentResolver.resolve(
          chapters: chapters,
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420),
          fallbackOpSpanSec: 90,
        );

        expect(plan.opening?.source, SkipSegmentSource.mpvChapter);
        expect(plan.opening?.start, const Duration(seconds: 30));
        expect(plan.opening?.canAutoSkip, isTrue);

        expect(plan.ending?.source, SkipSegmentSource.aniskip);
        expect(plan.ending?.start, const Duration(seconds: 1310));
        expect(plan.ending?.canAutoSkip, isTrue);
        expect(plan.fallbackOpSpanSec, 90);
      },
    );

    test(
      'disables canAutoSkip when cloud episodeLength drifts by more than 12s',
      () {
        const cloud = [
          CloudSkipInterval(
            id: 'cloud-op',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 40),
            end: Duration(seconds: 130),
            episodeLengthSec: 1420,
          ),
        ];

        // Actual duration is 1450s (30s sponsor bumper difference > 12s).
        final plan = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1450),
        );

        expect(plan.opening, isNotNull);
        expect(plan.opening!.canAutoSkip, isFalse);
      },
    );

    test('disables canAutoSkip when player duration is not yet known', () {
      const cloud = [
        CloudSkipInterval(
          id: 'cloud-op',
          kind: SkipSegmentKind.opening,
          start: Duration(seconds: 40),
          end: Duration(seconds: 130),
          episodeLengthSec: 1420,
        ),
      ];

      final plan = SkipSegmentResolver.resolve(
        chapters: const [],
        cloudIntervals: cloud,
        duration: Duration.zero,
      );

      expect(plan.opening, isNotNull);
      expect(plan.opening!.canAutoSkip, isFalse);
    });

    test(
      'clamps cloud end to duration and discards segments starting past duration',
      () {
        const cloud = [
          CloudSkipInterval(
            id: 'cloud-ed',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1340),
            end: Duration(seconds: 1430),
            episodeLengthSec: 1425,
          ),
          CloudSkipInterval(
            id: 'invalid-past-end',
            kind: SkipSegmentKind.recap,
            start: Duration(seconds: 1500),
            end: Duration(seconds: 1550),
            episodeLengthSec: 1425,
          ),
        ];

        final plan = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420),
        );

        expect(plan.recap, isNull);
        expect(plan.ending, isNotNull);
        expect(plan.ending!.end, const Duration(seconds: 1420));
        expect(
          plan.ending!.canAutoSkip,
          isFalse,
        ); // unclamped end exceeded duration
      },
    );

    test(
      'allows exact 12s drift boundary, clamps fallbackOpSpanSec, and sorts segments chronologically',
      () {
        const cloud = [
          CloudSkipInterval(
            id: '',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1310),
            end: Duration(seconds: 1400),
            episodeLengthSec: 1420,
          ),
          CloudSkipInterval(
            id: 'op-exact-12s',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 40),
            end: Duration(seconds: 130),
            episodeLengthSec: 1408, // |1420 - 1408| == 12s
          ),
          CloudSkipInterval(
            id: 'recap-over-12s',
            kind: SkipSegmentKind.recap,
            start: Duration(seconds: 5),
            end: Duration(seconds: 35),
            episodeLengthSec: 1407.9, // |1420 - 1407.9| == 12.1s > 12s
          ),
        ];

        final planLowFallback = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420),
          fallbackOpSpanSec: 10,
        );

        expect(planLowFallback.fallbackOpSpanSec, 30);
        expect(planLowFallback.segments.map((s) => s.kind).toList(), [
          SkipSegmentKind.recap,
          SkipSegmentKind.opening,
          SkipSegmentKind.ending,
        ]);
        expect(planLowFallback.opening!.canAutoSkip, isTrue);
        expect(planLowFallback.recap!.canAutoSkip, isFalse);
        expect(planLowFallback.ending!.id, 'aniskip-ending-1310000');

        final planHighFallback = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: const [],
          duration: const Duration(seconds: 1420),
          fallbackOpSpanSec: 300,
        );
        expect(planHighFallback.fallbackOpSpanSec, 180);
      },
    );

    test(
      'replaces an earlier drifted cloud interval when a later cloud interval of the same kind is drift-valid, while preserving L1 mpvChapter priority',
      () {
        const cloud = [
          CloudSkipInterval(
            id: 'op-drifted-tv',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 40),
            end: Duration(seconds: 130),
            episodeLengthSec: 1460, // |1420 - 1460| == 40s > 12s -> false
          ),
          CloudSkipInterval(
            id: 'op-valid-web',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 30),
            end: Duration(seconds: 120),
            episodeLengthSec: 1422, // |1420 - 1422| == 2s <= 12s -> true
          ),
          CloudSkipInterval(
            id: 'op-second-valid',
            kind: SkipSegmentKind.opening,
            start: Duration(seconds: 31),
            end: Duration(seconds: 121),
            episodeLengthSec: 1420, // ignored because op-valid-web already won
          ),
          CloudSkipInterval(
            id: 'ed-drifted-1',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1300),
            end: Duration(seconds: 1390),
            episodeLengthSec: 1460,
          ),
          CloudSkipInterval(
            id: 'ed-drifted-2',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1305),
            end: Duration(seconds: 1395),
            episodeLengthSec: 1470,
          ),
        ];

        final plan = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420),
        );

        expect(plan.opening?.id, 'aniskip-op-valid-web');
        expect(plan.opening?.canAutoSkip, isTrue);
        expect(plan.ending?.id, 'aniskip-ed-drifted-1');
        expect(plan.ending?.canAutoSkip, isFalse);

        // L1 mpvChapter still wins unconditionally over drift-valid cloud OP.
        final planWithMpv = SkipSegmentResolver.resolve(
          chapters: const [
            ParsedMpvChapter(
              index: 0,
              title: 'OP',
              start: Duration(seconds: 28),
              end: Duration(seconds: 118),
              kind: MpvChapterKind.opening,
            ),
          ],
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420),
        );
        expect(planWithMpv.opening?.source, SkipSegmentSource.mpvChapter);
        expect(planWithMpv.opening?.start, const Duration(seconds: 28));
      },
    );

    test(
      'rejects negative start timestamps in both chapters and cloud intervals',
      () {
        const chapters = [
          ParsedMpvChapter(
            index: 0,
            title: 'Corrupted OP',
            start: Duration(seconds: -5),
            end: Duration(seconds: 85),
            kind: MpvChapterKind.opening,
          ),
        ];
        const cloud = [
          CloudSkipInterval(
            id: 'negative-op',
            kind: SkipSegmentKind.opening,
            start: Duration(milliseconds: -100),
            end: Duration(seconds: 90),
            episodeLengthSec: 1420,
          ),
          CloudSkipInterval(
            id: 'negative-ed',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: -10),
            end: Duration(seconds: 80),
            episodeLengthSec: 1420,
          ),
        ];

        final plan = SkipSegmentResolver.resolve(
          chapters: chapters,
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420),
        );

        expect(plan.segments, isEmpty);
        expect(plan.opening, isNull);
        expect(plan.ending, isNull);
      },
    );
  });

  group('EpisodeSkipPlan.resolveActionFor (C-Part ending logic)', () {
    test('preserves C-Part when a story chapter >= 15s follows ED', () {
      const chapters = [
        ParsedMpvChapter(
          index: 0,
          title: 'ED',
          start: Duration(seconds: 1260),
          end: Duration(seconds: 1350),
          kind: MpvChapterKind.ending,
        ),
        ParsedMpvChapter(
          index: 1,
          title: 'C-Part Epilogue',
          start: Duration(seconds: 1350),
          end: Duration(seconds: 1410),
          kind: MpvChapterKind.story,
        ),
      ];
      final plan = SkipSegmentResolver.resolve(
        chapters: chapters,
        cloudIntervals: const [],
        duration: const Duration(seconds: 1420),
      );

      final action = plan.resolveActionFor(
        plan.ending!,
        duration: const Duration(seconds: 1420),
        hasNextEpisode: true,
      );

      expect(action.type, SkipActionType.seekTo);
      expect(action.targetPosition, const Duration(seconds: 1350));
      expect(action.label, '跳过片尾');
    });

    test('jumps to next episode when only Preview chapter follows ED', () {
      const chapters = [
        ParsedMpvChapter(
          index: 0,
          title: 'ED',
          start: Duration(seconds: 1305),
          end: Duration(seconds: 1395),
          kind: MpvChapterKind.ending,
        ),
        ParsedMpvChapter(
          index: 1,
          title: '次回予告',
          start: Duration(seconds: 1395),
          end: Duration(seconds: 1420),
          kind: MpvChapterKind.previewOrSponsor,
        ),
      ];
      final plan = SkipSegmentResolver.resolve(
        chapters: chapters,
        cloudIntervals: const [],
        duration: const Duration(seconds: 1420),
      );

      final action = plan.resolveActionFor(
        plan.ending!,
        duration: const Duration(seconds: 1420),
        hasNextEpisode: true,
      );

      expect(action.type, SkipActionType.nextEpisode);
      expect(action.label, '跳过片尾 · 下一集');
    });

    test(
      'cloud-only ED seeks to ending.end if >20s remain, else next episode',
      () {
        const cloud = [
          CloudSkipInterval(
            id: 'ed-1',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1250),
            end: Duration(seconds: 1340),
            episodeLengthSec: 1420,
          ),
        ];
        final planWithCpart = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1420), // 80s remaining > 20s
        );
        expect(
          planWithCpart
              .resolveActionFor(
                planWithCpart.ending!,
                duration: const Duration(seconds: 1420),
                hasNextEpisode: true,
              )
              .type,
          SkipActionType.seekTo,
        );

        final planAtTail = SkipSegmentResolver.resolve(
          chapters: const [],
          cloudIntervals: const [
            CloudSkipInterval(
              id: 'ed-2',
              kind: SkipSegmentKind.ending,
              start: Duration(seconds: 1315),
              end: Duration(seconds: 1405),
              episodeLengthSec: 1420,
            ),
          ],
          duration: const Duration(seconds: 1420), // 15s remaining <= 20s
        );
        expect(
          planAtTail
              .resolveActionFor(
                planAtTail.ending!,
                duration: const Duration(seconds: 1420),
                hasNextEpisode: true,
              )
              .type,
          SkipActionType.nextEpisode,
        );
      },
    );

    test(
      'hybrid L1 OP/Main chapters + L2 Aniskip ED falls back to tail duration check for C-Part',
      () {
        const chapters = [
          ParsedMpvChapter(
            index: 0,
            title: 'OP',
            start: Duration.zero,
            end: Duration(seconds: 90),
            kind: MpvChapterKind.opening,
          ),
          ParsedMpvChapter(
            index: 1,
            title: 'Main',
            start: Duration(seconds: 90),
            end: Duration(seconds: 1450),
            kind: MpvChapterKind.story,
          ),
        ];
        const cloud = [
          CloudSkipInterval(
            id: 'cloud-ed',
            kind: SkipSegmentKind.ending,
            start: Duration(seconds: 1310),
            end: Duration(seconds: 1400),
            episodeLengthSec: 1450,
          ),
        ];

        final plan = SkipSegmentResolver.resolve(
          chapters: chapters,
          cloudIntervals: cloud,
          duration: const Duration(seconds: 1450),
        );

        final action = plan.resolveActionFor(
          plan.ending!,
          duration: const Duration(seconds: 1450),
          hasNextEpisode: true,
        );

        expect(action.type, SkipActionType.seekTo);
        expect(action.targetPosition, const Duration(seconds: 1400));
        expect(action.label, '跳过片尾');
      },
    );
  });
}
