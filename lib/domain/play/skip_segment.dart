// lib/domain/play/skip_segment.dart

enum SkipSegmentKind { opening, ending, recap }

enum SkipSegmentSource { mpvChapter, aniskip }

enum MpvChapterKind { opening, ending, recap, previewOrSponsor, story }

class ParsedMpvChapter {
  const ParsedMpvChapter({
    required this.index,
    required this.title,
    required this.start,
    required this.end,
    required this.kind,
  });

  final int index;
  final String title;
  final Duration start;
  final Duration end;
  final MpvChapterKind kind;

  Duration get length => end - start;
}

class CloudSkipInterval {
  const CloudSkipInterval({
    required this.id,
    required this.kind,
    required this.start,
    required this.end,
    required this.episodeLengthSec,
  });

  final String id;
  final SkipSegmentKind kind;
  final Duration start;
  final Duration end;
  final double episodeLengthSec;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kind': kind.name,
    'startMs': start.inMilliseconds,
    'endMs': end.inMilliseconds,
    'episodeLengthSec': episodeLengthSec,
  };

  factory CloudSkipInterval.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String? ?? 'opening';
    final kind = SkipSegmentKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => SkipSegmentKind.opening,
    );
    return CloudSkipInterval(
      id: (json['id'] as String?) ?? '',
      kind: kind,
      start: Duration(milliseconds: (json['startMs'] as num?)?.round() ?? 0),
      end: Duration(milliseconds: (json['endMs'] as num?)?.round() ?? 0),
      episodeLengthSec: (json['episodeLengthSec'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class SkipSegment {
  const SkipSegment({
    required this.id,
    required this.kind,
    required this.source,
    required this.start,
    required this.end,
    required this.canAutoSkip,
    this.referenceEpisodeLengthSec,
    this.title,
  });

  final String id;
  final SkipSegmentKind kind;
  final SkipSegmentSource source;
  final Duration start;
  final Duration end;
  final bool canAutoSkip;
  final double? referenceEpisodeLengthSec;
  final String? title;

  Duration get length => end - start;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SkipSegment &&
          id == other.id &&
          kind == other.kind &&
          source == other.source &&
          start == other.start &&
          end == other.end &&
          canAutoSkip == other.canAutoSkip &&
          referenceEpisodeLengthSec == other.referenceEpisodeLengthSec &&
          title == other.title;

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    source,
    start,
    end,
    canAutoSkip,
    referenceEpisodeLengthSec,
    title,
  );
}

enum SkipActionType { seekTo, nextEpisode }

class SkipAction {
  const SkipAction.seekTo(Duration target, {required this.label})
    : type = SkipActionType.seekTo,
      targetPosition = target;

  const SkipAction.nextEpisode({required this.label})
    : type = SkipActionType.nextEpisode,
      targetPosition = null;

  final SkipActionType type;
  final Duration? targetPosition;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SkipAction &&
          type == other.type &&
          targetPosition == other.targetPosition &&
          label == other.label;

  @override
  int get hashCode => Object.hash(type, targetPosition, label);
}

class EpisodeSkipPlan {
  const EpisodeSkipPlan({
    this.segments = const [],
    this.chapters = const [],
    this.fallbackOpSpanSec = 85,
  });

  final List<SkipSegment> segments;
  final List<ParsedMpvChapter> chapters;
  final int fallbackOpSpanSec;

  SkipSegment? get opening => _firstOfKind(SkipSegmentKind.opening);
  SkipSegment? get ending => _firstOfKind(SkipSegmentKind.ending);
  SkipSegment? get recap => _firstOfKind(SkipSegmentKind.recap);

  SkipSegment? _firstOfKind(SkipSegmentKind kind) {
    for (final segment in segments) {
      if (segment.kind == kind) return segment;
    }
    return null;
  }

  SkipAction resolveActionFor(
    SkipSegment segment, {
    required Duration duration,
    required bool hasNextEpisode,
  }) {
    switch (segment.kind) {
      case SkipSegmentKind.opening:
        return SkipAction.seekTo(segment.end, label: '跳过片头');
      case SkipSegmentKind.recap:
        return SkipAction.seekTo(segment.end, label: '跳过前情提要');
      case SkipSegmentKind.ending:
        return _resolveEndingAction(
          ending: segment,
          duration: duration,
          hasNextEpisode: hasNextEpisode,
        );
    }
  }

  SkipAction _resolveEndingAction({
    required SkipSegment ending,
    required Duration duration,
    required bool hasNextEpisode,
  }) {
    final cPartThreshold = ending.end - const Duration(seconds: 1);
    final postEdChapters = chapters
        .where((chapter) => chapter.start >= cPartThreshold)
        .toList();
    if (postEdChapters.isNotEmpty) {
      final hasStoryAfterEnding = postEdChapters.any(
        (chapter) =>
            chapter.kind == MpvChapterKind.story &&
            chapter.length >= const Duration(seconds: 15),
      );
      if (hasStoryAfterEnding) {
        return SkipAction.seekTo(ending.end, label: '跳过片尾');
      }
      return hasNextEpisode
          ? const SkipAction.nextEpisode(label: '跳过片尾 · 下一集')
          : SkipAction.seekTo(ending.end, label: '跳过片尾');
    }

    if (duration > Duration.zero) {
      final tail = duration - ending.end;
      if (tail > const Duration(seconds: 20)) {
        return SkipAction.seekTo(ending.end, label: '跳过片尾');
      }
    }

    return hasNextEpisode
        ? const SkipAction.nextEpisode(label: '跳过片尾 · 下一集')
        : SkipAction.seekTo(ending.end, label: '跳过片尾');
  }
}
