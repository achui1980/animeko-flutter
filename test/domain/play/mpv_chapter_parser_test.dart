// test/domain/play/mpv_chapter_parser_test.dart
import 'dart:convert';

import 'package:animeko_flutter/domain/play/mpv_chapter_parser.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseMpvChapterList', () {
    test(
      'classifies Avant as story and OP/ED/Preview accurately from JSON',
      () {
        final raw = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 42.0},
          {'title': 'Part A', 'time': 132.0},
          {'title': 'Part B', 'time': 720.0},
          {'title': 'ED', 'time': 1320.0},
          {'title': 'Next Episode Preview', 'time': 1410.0},
        ]);

        final chapters = parseMpvChapterList(
          raw,
          duration: const Duration(seconds: 1425),
        );

        expect(chapters, hasLength(6));
        expect(chapters[0].kind, MpvChapterKind.story);
        expect(chapters[0].start, Duration.zero);
        expect(chapters[0].end, const Duration(seconds: 42));
        expect(chapters[0].length, const Duration(seconds: 42));

        expect(chapters[1].kind, MpvChapterKind.opening);
        expect(chapters[1].start, const Duration(seconds: 42));
        expect(chapters[1].end, const Duration(seconds: 132));

        expect(chapters[2].kind, MpvChapterKind.story);
        expect(chapters[3].kind, MpvChapterKind.story);

        expect(chapters[4].kind, MpvChapterKind.ending);
        expect(chapters[4].start, const Duration(seconds: 1320));
        expect(chapters[4].end, const Duration(seconds: 1410));

        expect(chapters[5].kind, MpvChapterKind.previewOrSponsor);
        expect(chapters[5].start, const Duration(seconds: 1410));
        expect(chapters[5].end, const Duration(seconds: 1425));
      },
    );

    test(
      'supports CJK/Japanese OP, ED, Recap, Sponsor, and Cold Open titles',
      () {
        final raw = [
          {'title': 'アバン', 'time': 0},
          {'title': '前情回顾', 'time': 20},
          {'title': 'オープニング', 'time': 50},
          {'title': '本編', 'time': 140},
          {'title': '片尾', 'time': 1300},
          {'title': '次回予告・提供', 'time': 1390},
        ];

        final chapters = parseMpvChapterList(
          raw,
          duration: const Duration(seconds: 1420),
        );

        expect(chapters.map((c) => c.kind).toList(), [
          MpvChapterKind.story,
          MpvChapterKind.recap,
          MpvChapterKind.opening,
          MpvChapterKind.story,
          MpvChapterKind.ending,
          MpvChapterKind.previewOrSponsor,
        ]);

        expect(
          classifyMpvChapterTitle('Next Ep'),
          MpvChapterKind.previewOrSponsor,
        );
        expect(
          classifyMpvChapterTitle('下集预告'),
          MpvChapterKind.previewOrSponsor,
        );
        expect(classifyMpvChapterTitle('下集'), MpvChapterKind.previewOrSponsor);
        expect(classifyMpvChapterTitle('赞助'), MpvChapterKind.previewOrSponsor);
        expect(classifyMpvChapterTitle('贊助'), MpvChapterKind.previewOrSponsor);
      },
    );

    test('sorts unsorted chapters and drops segments shorter than 5s', () {
      final raw = [
        {'title': 'Part A', 'time': 93.0},
        {'title': 'Opening 1', 'time': 3.0},
        {'title': 'Tiny Bumper', 'time': 0.0}, // 3s -> ignored
      ];

      final chapters = parseMpvChapterList(
        raw,
        duration: const Duration(seconds: 600),
      );

      expect(chapters, hasLength(2));
      expect(chapters[0].index, 0);
      expect(chapters[0].kind, MpvChapterKind.opening);
      expect(chapters[0].start, const Duration(seconds: 3));
      expect(chapters[0].end, const Duration(seconds: 93));
      expect(chapters[1].index, 1);
      expect(chapters[1].kind, MpvChapterKind.story);
    });

    test('returns empty list on malformed input or non-positive duration', () {
      expect(
        parseMpvChapterList('not-json', duration: const Duration(minutes: 24)),
        isEmpty,
      );
      expect(
        parseMpvChapterList([
          {'title': 'OP', 'time': 0.0},
        ], duration: Duration.zero),
        isEmpty,
      );
      expect(
        parseMpvChapterList(null, duration: const Duration(minutes: 24)),
        isEmpty,
      );
      expect(
        parseMpvChapterList('   ', duration: const Duration(minutes: 24)),
        isEmpty,
      );
    });
  });

  group('CloudSkipInterval JSON round-trip', () {
    test('serializes and deserializes cleanly', () {
      const original = CloudSkipInterval(
        id: 'skip-123',
        kind: SkipSegmentKind.opening,
        start: Duration(milliseconds: 42500),
        end: Duration(milliseconds: 132500),
        episodeLengthSec: 1420.0,
      );

      final restored = CloudSkipInterval.fromJson(original.toJson());
      expect(restored.id, original.id);
      expect(restored.kind, SkipSegmentKind.opening);
      expect(restored.start, const Duration(milliseconds: 42500));
      expect(restored.end, const Duration(milliseconds: 132500));
      expect(restored.episodeLengthSec, 1420.0);
    });
  });

  group('EpisodeSkipPlan & SkipSegment', () {
    const opSegment = SkipSegment(
      id: 'op-1',
      kind: SkipSegmentKind.opening,
      source: SkipSegmentSource.mpvChapter,
      start: Duration(seconds: 40),
      end: Duration(seconds: 130),
      canAutoSkip: true,
      title: 'OP',
    );
    const recapSegment = SkipSegment(
      id: 'recap-1',
      kind: SkipSegmentKind.recap,
      source: SkipSegmentSource.mpvChapter,
      start: Duration(seconds: 0),
      end: Duration(seconds: 40),
      canAutoSkip: false,
      title: 'Recap',
    );
    const edSegment = SkipSegment(
      id: 'ed-1',
      kind: SkipSegmentKind.ending,
      source: SkipSegmentSource.aniskip,
      start: Duration(seconds: 1310),
      end: Duration(seconds: 1400),
      canAutoSkip: true,
      referenceEpisodeLengthSec: 1420.0,
    );

    test('exposes opening, ending, recap getters and value equality', () {
      const plan = EpisodeSkipPlan(
        segments: [recapSegment, opSegment, edSegment],
      );

      expect(plan.opening, opSegment);
      expect(plan.recap, recapSegment);
      expect(plan.ending, edSegment);
      expect(opSegment.length, const Duration(seconds: 90));
      expect(
        opSegment,
        equals(
          const SkipSegment(
            id: 'op-1',
            kind: SkipSegmentKind.opening,
            source: SkipSegmentSource.mpvChapter,
            start: Duration(seconds: 40),
            end: Duration(seconds: 130),
            canAutoSkip: true,
            title: 'OP',
          ),
        ),
      );
    });

    test('resolves opening and recap actions to seekTo segment end', () {
      const plan = EpisodeSkipPlan(segments: [recapSegment, opSegment]);

      expect(
        plan.resolveActionFor(
          opSegment,
          duration: const Duration(seconds: 1420),
          hasNextEpisode: true,
        ),
        const SkipAction.seekTo(Duration(seconds: 130), label: '跳过片头'),
      );
      expect(
        plan.resolveActionFor(
          recapSegment,
          duration: const Duration(seconds: 1420),
          hasNextEpisode: true,
        ),
        const SkipAction.seekTo(Duration(seconds: 40), label: '跳过前情提要'),
      );
    });

    test(
      'resolves ending action based on C-part story chapter or tail duration',
      () {
        const planWithCPart = EpisodeSkipPlan(
          segments: [edSegment],
          chapters: [
            ParsedMpvChapter(
              index: 0,
              title: 'ED',
              start: Duration(seconds: 1310),
              end: Duration(seconds: 1400),
              kind: MpvChapterKind.ending,
            ),
            ParsedMpvChapter(
              index: 1,
              title: 'C-Part',
              start: Duration(seconds: 1400),
              end: Duration(seconds: 1425),
              kind: MpvChapterKind.story,
            ),
          ],
        );

        expect(
          planWithCPart.resolveActionFor(
            edSegment,
            duration: const Duration(seconds: 1425),
            hasNextEpisode: true,
          ),
          const SkipAction.seekTo(Duration(seconds: 1400), label: '跳过片尾'),
        );

        const planWithPreviewOnly = EpisodeSkipPlan(
          segments: [edSegment],
          chapters: [
            ParsedMpvChapter(
              index: 0,
              title: 'ED',
              start: Duration(seconds: 1310),
              end: Duration(seconds: 1400),
              kind: MpvChapterKind.ending,
            ),
            ParsedMpvChapter(
              index: 1,
              title: 'Next Episode Preview',
              start: Duration(seconds: 1400),
              end: Duration(seconds: 1425),
              kind: MpvChapterKind.previewOrSponsor,
            ),
          ],
        );

        expect(
          planWithPreviewOnly.resolveActionFor(
            edSegment,
            duration: const Duration(seconds: 1425),
            hasNextEpisode: true,
          ),
          const SkipAction.nextEpisode(label: '跳过片尾 · 下一集'),
        );
        expect(
          planWithPreviewOnly.resolveActionFor(
            edSegment,
            duration: const Duration(seconds: 1425),
            hasNextEpisode: false,
          ),
          const SkipAction.seekTo(Duration(seconds: 1400), label: '跳过片尾'),
        );

        const chapterlessPlan = EpisodeSkipPlan(segments: [edSegment]);
        // > 20s left after ending -> seekTo ending.end (post-credits scene)
        expect(
          chapterlessPlan.resolveActionFor(
            edSegment,
            duration: const Duration(seconds: 1430),
            hasNextEpisode: true,
          ),
          const SkipAction.seekTo(Duration(seconds: 1400), label: '跳过片尾'),
        );
        // <= 20s left after ending -> nextEpisode when available
        expect(
          chapterlessPlan.resolveActionFor(
            edSegment,
            duration: const Duration(seconds: 1415),
            hasNextEpisode: true,
          ),
          const SkipAction.nextEpisode(label: '跳过片尾 · 下一集'),
        );
      },
    );

    test(
      'falls back to tail duration check when chapters exist before ED but none start at or after ED end',
      () {
        const hybridPlan = EpisodeSkipPlan(
          segments: [edSegment],
          chapters: [
            ParsedMpvChapter(
              index: 0,
              title: 'OP',
              start: Duration.zero,
              end: Duration(seconds: 90),
              kind: MpvChapterKind.opening,
            ),
            ParsedMpvChapter(
              index: 1,
              title: 'Part A',
              start: Duration(seconds: 90),
              end: Duration(seconds: 1450),
              kind: MpvChapterKind.story,
            ),
          ],
        );

        expect(
          hybridPlan.resolveActionFor(
            edSegment,
            duration: const Duration(seconds: 1450),
            hasNextEpisode: true,
          ),
          const SkipAction.seekTo(Duration(seconds: 1400), label: '跳过片尾'),
        );
      },
    );
  });
}
