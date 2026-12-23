// lib/domain/play/skip_segment_resolver.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';

class SkipSegmentResolver {
  const SkipSegmentResolver._();

  static const int maxAutoSkipDriftSeconds = 12;

  static EpisodeSkipPlan resolve({
    required List<ParsedMpvChapter> chapters,
    required List<CloudSkipInterval> cloudIntervals,
    required Duration duration,
    int fallbackOpSpanSec = 85,
  }) {
    final segmentsByKind = <SkipSegmentKind, SkipSegment>{};

    // Tier 1: Embedded libmpv chapters win per segment kind.
    for (final chapter in chapters) {
      final kind = switch (chapter.kind) {
        MpvChapterKind.opening => SkipSegmentKind.opening,
        MpvChapterKind.ending => SkipSegmentKind.ending,
        MpvChapterKind.recap => SkipSegmentKind.recap,
        MpvChapterKind.previewOrSponsor || MpvChapterKind.story => null,
      };
      if (kind == null || segmentsByKind.containsKey(kind)) continue;
      if (chapter.start < Duration.zero || chapter.end <= chapter.start) {
        continue;
      }
      if (duration > Duration.zero && chapter.start >= duration) continue;
      final clampedEnd = duration > Duration.zero && chapter.end > duration
          ? duration
          : chapter.end;
      if (clampedEnd <= chapter.start) continue;

      segmentsByKind[kind] = SkipSegment(
        id: 'mpv-${kind.name}-${chapter.start.inMilliseconds}',
        kind: kind,
        source: SkipSegmentSource.mpvChapter,
        start: chapter.start,
        end: clampedEnd,
        canAutoSkip: true,
        title: chapter.title,
      );
    }

    // Tier 2: Cloud Aniskip intervals fill any missing segment kinds, and a
    // drift-valid cloud interval can replace an earlier drifted cloud interval
    // of the same kind.
    for (final interval in cloudIntervals) {
      final existing = segmentsByKind[interval.kind];
      if (existing != null &&
          (existing.source == SkipSegmentSource.mpvChapter ||
              existing.canAutoSkip)) {
        continue;
      }
      if (interval.start < Duration.zero || interval.end <= interval.start) {
        continue;
      }
      if (duration > Duration.zero && interval.start >= duration) continue;

      final fitsWithinDuration =
          duration > Duration.zero && interval.end <= duration;
      final clampedEnd = duration > Duration.zero && interval.end > duration
          ? duration
          : interval.end;
      if (clampedEnd <= interval.start) continue;

      final driftWithinBounds =
          duration > Duration.zero &&
          interval.episodeLengthSec > 0 &&
          (duration.inMilliseconds / 1000.0 - interval.episodeLengthSec)
                  .abs() <=
              maxAutoSkipDriftSeconds;
      final canAutoSkip = fitsWithinDuration && driftWithinBounds;
      if (existing != null && !canAutoSkip) continue;

      segmentsByKind[interval.kind] = SkipSegment(
        id: interval.id.isNotEmpty
            ? 'aniskip-${interval.id}'
            : 'aniskip-${interval.kind.name}-${interval.start.inMilliseconds}',
        kind: interval.kind,
        source: SkipSegmentSource.aniskip,
        start: interval.start,
        end: clampedEnd,
        canAutoSkip: canAutoSkip,
        referenceEpisodeLengthSec: interval.episodeLengthSec,
      );
    }

    final merged = segmentsByKind.values.toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    return EpisodeSkipPlan(
      segments: merged,
      chapters: chapters,
      fallbackOpSpanSec: fallbackOpSpanSec.clamp(30, 180),
    );
  }
}
