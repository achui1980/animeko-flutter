# Auto OP/ED Detection & Smart Skipping Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add automatic OP/ED interval detection (embedded `libmpv` chapters + `AniList`/`Aniskip` cloud timestamps + Drift SQLite cache + per-subject OP memory), seek-bar highlight bands, a floating skip/undo pill, C-Part post-credits protection, and settings toggles across macOS, Windows, Android, and iOS.

**Architecture:** Pure-Dart domain engines (`MpvChapterParser`, `SkipSegmentResolver`, `SkipPromptEngine`, and `@riverpod` `EpisodeSkipController`) resolve L1 `libmpv` chapters and L2 `AniList`→`Aniskip` cloud intervals (cached in Drift schema v6 tables `MalSubjectMappings` and `EpisodeSkipCache` with ±12s duration-drift safety) into an `EpisodeSkipPlan`. `PlayerScreen` and `PlayerBottomBar` render seek-bar OP/ED capsules (`SkipSegmentSliderTrackShape`) and a floating prompt/undo pill (`SkipSegmentOverlayPill`) driven by playback position ticks without blocking video startup.

**Tech Stack:** Flutter 3.41.6 / Dart 3.11.4, Riverpod 3.x (`riverpod_annotation: 4.0.2` + `build_runner`), Drift SQLite (`schemaVersion: 6`), `dio` (inheriting global `ProxyHttpOverrides`), `shared_preferences`, `media_kit` (`libmpv` `chapter-list`).

**Spec:** `docs/superpowers/specs/2026-12-23-auto-op-ed-skip-design.md`

## Global Constraints

- **Pure Dart in `lib/domain/`**: Every new file under `lib/domain/play/` MUST have zero `package:flutter` imports.
- **Riverpod 3.x codegen**: Declare all providers with `@riverpod` / `@Riverpod(...)` and `Ref` (not `AutoDisposeProviderRef`) and run `dart run build_runner build --delete-conflicting-outputs` whenever adding/editing annotated classes, functions, or Drift tables.
- **Cold-open (`Avant`) protection**: OP chapter matching (`(?:^|\b)(op|opening|intro)(?:\b|\d|$)|片头|片頭|オープニング`) MUST NOT match `avant`, `cold open`, or `アバン` so pre-title story scenes are never skipped.
- **Duration drift guard**: L2 `Aniskip` intervals only set `canAutoSkip = true` when `duration > Duration.zero`, `episodeLengthSec > 0`, `(duration.inSeconds - episodeLengthSec).abs() <= 12`, and `segment.end <= duration`.
- **Smart C-Part ending rule**: Skipping ED seeks to `ending.end` when an embedded story chapter `>= 15s` starts at/after `ending.end - 1s`, or (when chapters are absent) when `duration - ending.end > 20s`; otherwise jumps to the next episode if available (`跳过片尾 · 下一集`), falling back to `seekTo(ending.end)`.
- **Non-blocking & fail-open**: Cloud lookups (`graphql.anilist.co`, `api.aniskip.com`) use 5-second timeouts, never delay `Player.open`, and swallow network/DB errors silently so offline playback and unmocked widget harnesses never throw.
- **Exact UI keys & copy**:
  - Floating prompt pill: `Key('skip-segment-pill')`, dismiss button: `Key('skip-segment-dismiss')`
  - Auto-skip undo toast: `Key('skip-undo-pill')` (`已自动跳过片头` / `已自动跳过片尾`), undo button: `Key('skip-undo-button')` (`撤销`)
  - Manual bottom-bar button: `Key('skip-intro-button')`
  - Settings switches: `Key('settings-auto-skip-op')` (`自动跳过片头 (OP)`) and `Key('settings-auto-skip-ed')` (`自动跳过片尾 (ED)`)
- **Quality gates**: `dart format lib test`, `flutter analyze` (zero issues), and `flutter test` must pass.

---

## File Map

- **Create** `lib/domain/play/skip_segment.dart` — Pure value types: `SkipSegmentKind`, `SkipSegmentSource`, `MpvChapterKind`, `ParsedMpvChapter`, `CloudSkipInterval`, `SkipSegment`, `SkipActionType`, `SkipAction`, `EpisodeSkipPlan`.
- **Create** `lib/domain/play/mpv_chapter_parser.dart` — Parses raw `libmpv` `chapter-list` JSON string or `List` into typed `ParsedMpvChapter` spans.
- **Create** `lib/domain/play/skip_segment_resolver.dart` — Merges L1 chapters + L2 cloud intervals with ±12s drift check and C-Part ending action resolution.
- **Create** `lib/domain/play/skip_prompt_engine.dart` — Pure state machine managing active prompt visibility (8s auto-hide + `controlsVisible`), auto-skip trigger (`[start, start + 4s]`), manual-seek suppression, casting guard, and 5s undo window.
- **Modify** `lib/data/local_database.dart` (+ regenerated `lib/data/local_database.g.dart`) — Adds `MalSubjectMappings` and `EpisodeSkipCache` tables and bumps `schemaVersion` from `5` to `6`.
- **Create** `lib/data/play/skip_cache_repository.dart` (+ `lib/data/play/skip_cache_repository.g.dart`) — Drift persistence + TTL policies (permanent positive MAL, 7d negative MAL, 30d non-empty skip times, 3d empty skip times).
- **Create** `lib/data/play/anilist_mal_mapper.dart` (+ `lib/data/play/anilist_mal_mapper.g.dart`) — `AniList` GraphQL search + Bangumi `SubjectDetail` disambiguator (`score >= 65`).
- **Create** `lib/data/play/aniskip_api.dart` (+ `lib/data/play/aniskip_api.g.dart`) — `Aniskip` v2 REST client + episode number normalization (`12.0` → `'12'`, `12.5` → `'12.5'`).
- **Modify** `lib/data/settings/playback_preferences_storage.dart` — Adds `autoSkipOp`, `autoSkipEd`, and per-subject `getSubjectOpSpanSec` / `setSubjectOpSpanSec`.
- **Modify** `lib/ui/settings/playback_preferences_sheet.dart` — Adds `自动跳过片头 (OP)` and `自动跳过片尾 (ED)` switches.
- **Create** `lib/domain/play/episode_skip_controller.dart` (+ `lib/domain/play/episode_skip_controller.g.dart`) — `@riverpod` controller combining L1 `mpv` chapters, L2 cached/live `AniList`+`Aniskip`, and L3 per-subject OP span memory.
- **Create** `lib/ui/player/skip_segment_slider_track.dart` — Custom `RoundedRectSliderTrackShape` painting OP (Amber) and ED (Cyan) highlight capsules on the seek bar.
- **Create** `lib/ui/player/skip_segment_overlay_pill.dart` — Floating translucent prompt pill & auto-skip undo toast widget.
- **Modify** `lib/ui/player/player_bottom_bar.dart` — Wires `SkipSegmentSliderTrackShape` and dynamic skip-intro button label.
- **Modify** `lib/ui/player/player_screen.dart` — Connects `mpv` `chapter-list` + `duration`, position ticks, `SkipPromptEngine`, casting/local seeks, keyboard shortcut `S`, and `SkipSegmentOverlayPill`.
- **Tests**:
  - `test/domain/play/mpv_chapter_parser_test.dart`
  - `test/domain/play/skip_segment_resolver_test.dart`
  - `test/domain/play/skip_prompt_engine_test.dart`
  - `test/data/play/skip_cache_repository_test.dart`
  - `test/data/play/anilist_mal_mapper_test.dart`
  - `test/data/play/aniskip_api_test.dart`
  - `test/data/settings/playback_preferences_storage_test.dart`
  - `test/ui/settings/playback_preferences_sheet_test.dart`
  - `test/domain/play/episode_skip_controller_test.dart`
  - `test/ui/player/skip_segment_overlay_pill_test.dart`
  - `test/ui/player/player_bottom_bar_test.dart`
  - `test/ui/player/player_screen_test.dart`

---

### Task 1: Core Skip Domain Value Types & `MpvChapterParser`

**Files:**
- Create: `lib/domain/play/skip_segment.dart`
- Create: `lib/domain/play/mpv_chapter_parser.dart`
- Test: `test/domain/play/mpv_chapter_parser_test.dart`

**Interfaces:**
- Consumes: Dart core libraries (`dart:convert`) only.
- Produces:
  - `enum SkipSegmentKind { opening, ending, recap }`
  - `enum SkipSegmentSource { mpvChapter, aniskip }`
  - `enum MpvChapterKind { opening, ending, recap, previewOrSponsor, story }`
  - `class ParsedMpvChapter { const ParsedMpvChapter({required int index, required String title, required Duration start, required Duration end, required MpvChapterKind kind}); Duration get length => end - start; }`
  - `class CloudSkipInterval { const CloudSkipInterval({required String id, required SkipSegmentKind kind, required Duration start, required Duration end, required double episodeLengthSec}); Map<String, dynamic> toJson(); factory CloudSkipInterval.fromJson(Map<String, dynamic> json); }`
  - `class SkipSegment { const SkipSegment({required String id, required SkipSegmentKind kind, required SkipSegmentSource source, required Duration start, required Duration end, required bool canAutoSkip, double? referenceEpisodeLengthSec, String? title}); Duration get length => end - start; }`
  - `enum SkipActionType { seekTo, nextEpisode }`
  - `class SkipAction { const SkipAction.seekTo(Duration targetPosition, {required String label}); const SkipAction.nextEpisode({required String label}); }`
  - `class EpisodeSkipPlan { const EpisodeSkipPlan({List<SkipSegment> segments = const [], List<ParsedMpvChapter> chapters = const [], int fallbackOpSpanSec = 85}); SkipSegment? get opening; SkipSegment? get ending; SkipSegment? get recap; SkipAction resolveActionFor(SkipSegment segment, {required Duration duration, required bool hasNextEpisode}); }`
  - `List<ParsedMpvChapter> parseMpvChapterList(dynamic rawChapters, {required Duration duration})`

- [ ] **Step 1: Write the failing test in `test/domain/play/mpv_chapter_parser_test.dart`**

```dart
// test/domain/play/mpv_chapter_parser_test.dart
import 'dart:convert';

import 'package:animeko_flutter/domain/play/mpv_chapter_parser.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseMpvChapterList', () {
    test('classifies Avant as story and OP/ED/Preview accurately from JSON', () {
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
    });

    test('supports CJK/Japanese OP, ED, Recap, Sponsor, and Cold Open titles', () {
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
    });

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
      expect(chapters[0].kind, MpvChapterKind.opening);
      expect(chapters[0].start, const Duration(seconds: 3));
      expect(chapters[0].end, const Duration(seconds: 93));
      expect(chapters[1].kind, MpvChapterKind.story);
    });

    test('returns empty list on malformed input or non-positive duration', () {
      expect(
        parseMpvChapterList('not-json', duration: const Duration(minutes: 24)),
        isEmpty,
      );
      expect(
        parseMpvChapterList(
          [{'title': 'OP', 'time': 0.0}],
          duration: Duration.zero,
        ),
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
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/play/mpv_chapter_parser_test.dart`
Expected: FAIL with missing imports `lib/domain/play/mpv_chapter_parser.dart` and `lib/domain/play/skip_segment.dart`.

- [ ] **Step 3: Implement `lib/domain/play/skip_segment.dart` and `lib/domain/play/mpv_chapter_parser.dart`**

Create `lib/domain/play/skip_segment.dart`:

```dart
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
    if (chapters.isNotEmpty) {
      final cPartThreshold = ending.end - const Duration(seconds: 1);
      final hasStoryAfterEnding = chapters.any(
        (chapter) =>
            chapter.kind == MpvChapterKind.story &&
            chapter.start >= cPartThreshold &&
            chapter.length >= const Duration(seconds: 15),
      );
      if (hasStoryAfterEnding) {
        return SkipAction.seekTo(ending.end, label: '跳过片尾');
      }
      return hasNextEpisode
          ? const SkipAction.nextEpisode(label: '跳过片尾 · 下一集')
          : SkipAction.seekTo(ending.end, label: '跳过片尾');
    }

    if (duration > Duration.zero &&
        duration - ending.end > const Duration(seconds: 20)) {
      return SkipAction.seekTo(ending.end, label: '跳过片尾');
    }

    return hasNextEpisode
        ? const SkipAction.nextEpisode(label: '跳过片尾 · 下一集')
        : SkipAction.seekTo(ending.end, label: '跳过片尾');
  }
}
```

Create `lib/domain/play/mpv_chapter_parser.dart`:

```dart
// lib/domain/play/mpv_chapter_parser.dart
import 'dart:convert';

import 'package:animeko_flutter/domain/play/skip_segment.dart';

final RegExp _openingPattern = RegExp(
  r'(?:^|\b)(op|opening|intro)(?:\b|\d|$)|片头|片頭|オープニング',
  caseSensitive: false,
);

final RegExp _endingPattern = RegExp(
  r'(?:^|\b)(ed|ending|outro|credits)(?:\b|\d|$)|片尾|エンディング',
  caseSensitive: false,
);

final RegExp _previewOrSponsorPattern = RegExp(
  r'(?:^|\b)(preview|next\s*episode|pv|sponsor)(?:\b|$)|预告|預告|次回|提供',
  caseSensitive: false,
);

final RegExp _recapPattern = RegExp(
  r'(?:^|\b)(recap|previously)(?:\b|$)|前情|回顾|回顧|あらすじ',
  caseSensitive: false,
);

const Duration _minChapterLength = Duration(seconds: 5);

List<ParsedMpvChapter> parseMpvChapterList(
  dynamic rawChapters, {
  required Duration duration,
}) {
  if (rawChapters == null || duration <= Duration.zero) {
    return const [];
  }

  List<dynamic>? decodedList;
  if (rawChapters is String) {
    final trimmed = rawChapters.trim();
    if (trimmed.isEmpty) return const [];
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is List) {
        decodedList = decoded;
      }
    } catch (_) {
      return const [];
    }
  } else if (rawChapters is List) {
    decodedList = rawChapters;
  }

  if (decodedList == null || decodedList.isEmpty) {
    return const [];
  }

  final rawEntries = <({String title, Duration start})>[];
  for (final item in decodedList) {
    if (item is! Map) continue;
    final timeRaw = item['time'];
    final seconds = switch (timeRaw) {
      num() => timeRaw.toDouble(),
      String() => double.tryParse(timeRaw),
      _ => null,
    };
    if (seconds == null || !seconds.isFinite || seconds < 0) continue;
    final start = Duration(milliseconds: (seconds * 1000).round());
    if (start >= duration) continue;
    final title = (item['title']?.toString() ?? '').trim();
    rawEntries.add((title: title, start: start));
  }

  if (rawEntries.isEmpty) return const [];
  rawEntries.sort((a, b) => a.start.compareTo(b.start));

  final result = <ParsedMpvChapter>[];
  for (var i = 0; i < rawEntries.length; i++) {
    final current = rawEntries[i];
    final nextStart = i + 1 < rawEntries.length
        ? rawEntries[i + 1].start
        : duration;
    final end = nextStart > duration ? duration : nextStart;
    if (end <= current.start || end - current.start < _minChapterLength) {
      continue;
    }
    result.add(
      ParsedMpvChapter(
        index: result.length,
        title: current.title,
        start: current.start,
        end: end,
        kind: classifyMpvChapterTitle(current.title),
      ),
    );
  }
  return result;
}

MpvChapterKind classifyMpvChapterTitle(String title) {
  final normalized = title.trim();
  if (normalized.isEmpty) return MpvChapterKind.story;
  if (_previewOrSponsorPattern.hasMatch(normalized)) {
    return MpvChapterKind.previewOrSponsor;
  }
  if (_recapPattern.hasMatch(normalized)) {
    return MpvChapterKind.recap;
  }
  if (_openingPattern.hasMatch(normalized)) {
    return MpvChapterKind.opening;
  }
  if (_endingPattern.hasMatch(normalized)) {
    return MpvChapterKind.ending;
  }
  return MpvChapterKind.story;
}
```

- [ ] **Step 4: Run test and analyzer to verify they pass**

Run: `flutter test test/domain/play/mpv_chapter_parser_test.dart && flutter analyze lib/domain/play/skip_segment.dart lib/domain/play/mpv_chapter_parser.dart`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/domain/play/skip_segment.dart lib/domain/play/mpv_chapter_parser.dart test/domain/play/mpv_chapter_parser_test.dart && rtk git commit -m "feat(play): add skip segment models and mpv chapter parser"
```

---

### Task 2: Three-Tier `SkipSegmentResolver` & C-Part Ending Resolution

**Files:**
- Create: `lib/domain/play/skip_segment_resolver.dart`
- Test: `test/domain/play/skip_segment_resolver_test.dart`

**Interfaces:**
- Consumes: `ParsedMpvChapter`, `CloudSkipInterval`, `SkipSegment`, `EpisodeSkipPlan` from `lib/domain/play/skip_segment.dart`.
- Produces:
  - `class SkipSegmentResolver { static const int maxAutoSkipDriftSeconds = 12; static EpisodeSkipPlan resolve({required List<ParsedMpvChapter> chapters, required List<CloudSkipInterval> cloudIntervals, required Duration duration, int fallbackOpSpanSec = 85}); }`

- [ ] **Step 1: Write the failing test in `test/domain/play/skip_segment_resolver_test.dart`**

```dart
// test/domain/play/skip_segment_resolver_test.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/play/skip_segment_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SkipSegmentResolver.resolve', () {
    test('prefers L1 mpv chapters per kind and fills missing ED from L2 Aniskip', () {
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
    });

    test('disables canAutoSkip when cloud episodeLength drifts by more than 12s', () {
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
    });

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

    test('clamps cloud end to duration and discards segments starting past duration', () {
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
      expect(plan.ending!.canAutoSkip, isFalse); // unclamped end exceeded duration
    });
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

    test('cloud-only ED seeks to ending.end if >20s remain, else next episode', () {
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
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/play/skip_segment_resolver_test.dart`
Expected: FAIL with missing `lib/domain/play/skip_segment_resolver.dart`.

- [ ] **Step 3: Implement `lib/domain/play/skip_segment_resolver.dart`**

```dart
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

    // Tier 2: Cloud Aniskip intervals fill any missing segment kinds.
    for (final interval in cloudIntervals) {
      if (segmentsByKind.containsKey(interval.kind)) continue;
      if (interval.end <= interval.start) continue;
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
          (duration.inMilliseconds / 1000.0 - interval.episodeLengthSec).abs() <=
              maxAutoSkipDriftSeconds;

      segmentsByKind[interval.kind] = SkipSegment(
        id: interval.id.isNotEmpty
            ? 'aniskip-${interval.id}'
            : 'aniskip-${interval.kind.name}-${interval.start.inMilliseconds}',
        kind: interval.kind,
        source: SkipSegmentSource.aniskip,
        start: interval.start,
        end: clampedEnd,
        canAutoSkip: fitsWithinDuration && driftWithinBounds,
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
```

- [ ] **Step 4: Run test and analyzer to verify they pass**

Run: `flutter test test/domain/play/skip_segment_resolver_test.dart && flutter analyze lib/domain/play/`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/domain/play/skip_segment_resolver.dart test/domain/play/skip_segment_resolver_test.dart && rtk git commit -m "feat(play): add three-tier SkipSegmentResolver and C-Part ending guard"
```

---

### Task 3: `SkipPromptEngine` Pure Dart State Machine

**Files:**
- Create: `lib/domain/play/skip_prompt_engine.dart`
- Test: `test/domain/play/skip_prompt_engine_test.dart`

**Interfaces:**
- Consumes: `SkipSegment`, `SkipSegmentKind`, `SkipAction`, `SkipActionType`, `EpisodeSkipPlan` from `lib/domain/play/skip_segment.dart`.
- Produces:
  - `class ActiveSkipPrompt { const ActiveSkipPrompt({required SkipSegment segment, required SkipAction action, required bool isVisible}); }`
  - `class UndoSkipBanner { const UndoSkipBanner({required SkipSegment segment, required Duration originPosition, required DateTime expiresAt}); String get message; }`
  - `class SkipTickOutcome { const SkipTickOutcome({this.immediateCommand, this.prompt, this.undoBanner}); }`
  - `class SkipPromptEngine { SkipPromptEngine({DateTime Function()? now}); void reset(); void onUserSeek(Duration target); void dismiss(String segmentId); SkipAction? undo(); SkipTickOutcome onPositionTick({required Duration position, required Duration duration, required EpisodeSkipPlan plan, required bool autoSkipOp, required bool autoSkipEd, required bool autoPlayNext, required bool hasNextEpisode, required bool isCasting, required bool controlsVisible}); }`

- [ ] **Step 1: Write the failing test in `test/domain/play/skip_prompt_engine_test.dart`**

```dart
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

  test('manual mode shows pill for 8s on entry, hides, and re-shows when controlsVisible', () {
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
  });

  test('auto-skip fires on natural entry, emits 5s undo banner, and undo prevents re-skip', () {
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
    expect(triggered.immediateCommand?.targetPosition, const Duration(seconds: 120));
    expect(triggered.undoBanner?.message, '已自动跳过片头');

    // Undo restores origin position and suppresses re-triggering.
    final undoCmd = engine.undo();
    expect(undoCmd?.targetPosition, const Duration(seconds: 30, milliseconds: 500));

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
  });

  test('manual seek into middle of OP suppresses auto-skip while keeping manual prompt', () {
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
  });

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
    expect(edTick.immediateCommand?.targetPosition, const Duration(seconds: 1410));
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/play/skip_prompt_engine_test.dart`
Expected: FAIL with missing `lib/domain/play/skip_prompt_engine.dart`.

- [ ] **Step 3: Implement `lib/domain/play/skip_prompt_engine.dart`**

```dart
// lib/domain/play/skip_prompt_engine.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';

class ActiveSkipPrompt {
  const ActiveSkipPrompt({
    required this.segment,
    required this.action,
    required this.isVisible,
  });

  final SkipSegment segment;
  final SkipAction action;
  final bool isVisible;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActiveSkipPrompt &&
          segment == other.segment &&
          action == other.action &&
          isVisible == other.isVisible;

  @override
  int get hashCode => Object.hash(segment, action, isVisible);
}

class UndoSkipBanner {
  const UndoSkipBanner({
    required this.segment,
    required this.originPosition,
    required this.expiresAt,
  });

  final SkipSegment segment;
  final Duration originPosition;
  final DateTime expiresAt;

  String get message =>
      segment.kind == SkipSegmentKind.opening ? '已自动跳过片头' : '已自动跳过片尾';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UndoSkipBanner &&
          segment == other.segment &&
          originPosition == other.originPosition &&
          expiresAt == other.expiresAt;

  @override
  int get hashCode => Object.hash(segment, originPosition, expiresAt);
}

class SkipTickOutcome {
  const SkipTickOutcome({
    this.immediateCommand,
    this.prompt,
    this.undoBanner,
  });

  final SkipAction? immediateCommand;
  final ActiveSkipPrompt? prompt;
  final UndoSkipBanner? undoBanner;
}

class SkipPromptEngine {
  SkipPromptEngine({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const Duration _tailBuffer = Duration(seconds: 3);
  static const Duration _naturalEntryWindow = Duration(seconds: 4);
  static const Duration _promptVisibleWindow = Duration(seconds: 8);
  static const Duration _undoVisibleWindow = Duration(seconds: 5);

  final DateTime Function() _now;

  Duration? _lastPosition;
  String? _enteredSegmentId;
  DateTime? _enteredAt;
  bool _manualEntry = false;
  bool _pendingUserSeek = false;
  final Set<String> _dismissedIds = <String>{};
  final Set<String> _autoSkippedIds = <String>{};
  UndoSkipBanner? _undoBanner;

  void reset() {
    _lastPosition = null;
    _enteredSegmentId = null;
    _enteredAt = null;
    _manualEntry = false;
    _pendingUserSeek = false;
    _dismissedIds.clear();
    _autoSkippedIds.clear();
    _undoBanner = null;
  }

  void onUserSeek(Duration target) {
    _pendingUserSeek = true;
    _lastPosition = target;
  }

  void dismiss(String segmentId) {
    _dismissedIds.add(segmentId);
  }

  SkipAction? undo() {
    final banner = _undoBanner;
    if (banner == null) return null;
    _undoBanner = null;
    _dismissedIds.add(banner.segment.id);
    _pendingUserSeek = true;
    return SkipAction.seekTo(banner.originPosition, label: '撤销');
  }

  SkipTickOutcome onPositionTick({
    required Duration position,
    required Duration duration,
    required EpisodeSkipPlan plan,
    required bool autoSkipOp,
    required bool autoSkipEd,
    required bool autoPlayNext,
    required bool hasNextEpisode,
    required bool isCasting,
    required bool controlsVisible,
  }) {
    final now = _now();
    if (_undoBanner != null && !now.isBefore(_undoBanner!.expiresAt)) {
      _undoBanner = null;
    }

    final jumpedAbruptly =
        _lastPosition != null &&
        (position - _lastPosition!).abs() > _naturalEntryWindow;
    final wasUserSeek = _pendingUserSeek || jumpedAbruptly;
    _pendingUserSeek = false;
    _lastPosition = position;

    final activeSegment = _findActivePromptableSegment(position, plan);
    if (activeSegment == null) {
      _enteredSegmentId = null;
      _enteredAt = null;
      _manualEntry = false;
      return SkipTickOutcome(undoBanner: _undoBanner);
    }

    if (_enteredSegmentId != activeSegment.id) {
      _enteredSegmentId = activeSegment.id;
      _enteredAt = now;
      final inHeadWindow =
          position <= activeSegment.start + _naturalEntryWindow;
      _manualEntry = wasUserSeek || !inHeadWindow;
    }

    if (_dismissedIds.contains(activeSegment.id)) {
      return SkipTickOutcome(undoBanner: _undoBanner);
    }

    final autoEnabledForKind = switch (activeSegment.kind) {
      SkipSegmentKind.opening => autoSkipOp,
      SkipSegmentKind.ending => autoSkipEd,
      SkipSegmentKind.recap => false,
    };

    final shouldAutoSkip =
        autoEnabledForKind &&
        activeSegment.canAutoSkip &&
        !isCasting &&
        !_manualEntry &&
        !_autoSkippedIds.contains(activeSegment.id) &&
        position <= activeSegment.start + _naturalEntryWindow;

    if (shouldAutoSkip) {
      _autoSkippedIds.add(activeSegment.id);
      var command = plan.resolveActionFor(
        activeSegment,
        duration: duration,
        hasNextEpisode: hasNextEpisode,
      );
      if (command.type == SkipActionType.nextEpisode && !autoPlayNext) {
        command = SkipAction.seekTo(activeSegment.end, label: '跳过片尾');
      }
      _undoBanner = UndoSkipBanner(
        segment: activeSegment,
        originPosition: position,
        expiresAt: now.add(_undoVisibleWindow),
      );
      return SkipTickOutcome(
        immediateCommand: command,
        undoBanner: _undoBanner,
      );
    }

    final action = plan.resolveActionFor(
      activeSegment,
      duration: duration,
      hasNextEpisode: hasNextEpisode,
    );
    final withinInitialWindow =
        _enteredAt != null &&
        now.isBefore(_enteredAt!.add(_promptVisibleWindow));
    final isVisible = controlsVisible || withinInitialWindow;

    return SkipTickOutcome(
      prompt: ActiveSkipPrompt(
        segment: activeSegment,
        action: action,
        isVisible: isVisible,
      ),
      undoBanner: _undoBanner,
    );
  }

  SkipSegment? _findActivePromptableSegment(
    Duration position,
    EpisodeSkipPlan plan,
  ) {
    for (final segment in plan.segments) {
      if (segment.kind != SkipSegmentKind.opening &&
          segment.kind != SkipSegmentKind.ending) {
        continue;
      }
      final activeEnd = segment.end - _tailBuffer;
      if (activeEnd <= segment.start) continue;
      if (position >= segment.start && position < activeEnd) {
        return segment;
      }
    }
    return null;
  }
}
```

- [ ] **Step 4: Run test and analyzer to verify they pass**

Run: `flutter test test/domain/play/skip_prompt_engine_test.dart && flutter analyze lib/domain/play/`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/domain/play/skip_prompt_engine.dart test/domain/play/skip_prompt_engine_test.dart && rtk git commit -m "feat(play): add SkipPromptEngine state machine with auto-skip and undo"
```

---

### Task 4: Drift Schema v6 (`MalSubjectMappings` + `EpisodeSkipCache`) & `SkipCacheRepository`

**Files:**
- Modify: `lib/data/local_database.dart` (lines 125-210)
- Regenerate: `lib/data/local_database.g.dart`
- Create: `lib/data/play/skip_cache_repository.dart` (+ generated `lib/data/play/skip_cache_repository.g.dart`)
- Test: `test/data/play/skip_cache_repository_test.dart`

**Interfaces:**
- Consumes: `AppDatabase` (`appDatabaseProvider`) from `lib/data/local_database.dart`, `CloudSkipInterval` from `lib/domain/play/skip_segment.dart`.
- Produces:
  - Drift tables `MalSubjectMappings` (`subjectId` PK, `malId` nullable int, `resolvedAt` DateTime) and `EpisodeSkipCache` (`malId` int, `episodeNumber` text, `payloadJson` text, `fetchedAt` DateTime, PK `{malId, episodeNumber}`).
  - `class MalLookupCacheEntry { const MalLookupCacheEntry({required this.malId}); final int? malId; }`
  - `class SkipCacheRepository { SkipCacheRepository(AppDatabase db, {DateTime Function() now = DateTime.now}); static const Duration negativeMalTtl = Duration(days: 7); static const Duration positiveSkipTtl = Duration(days: 30); static const Duration emptySkipTtl = Duration(days: 3); Future<MalLookupCacheEntry?> readMalId(int subjectId); Future<void> saveMalId(int subjectId, int? malId); Future<List<CloudSkipInterval>?> readSkipIntervals(int malId, String episodeNumber); Future<void> saveSkipIntervals(int malId, String episodeNumber, List<CloudSkipInterval> intervals); }`
  - `@riverpod SkipCacheRepository skipCacheRepository(Ref ref)`

- [ ] **Step 1: Write the failing test in `test/data/play/skip_cache_repository_test.dart`**

```dart
// test/data/play/skip_cache_repository_test.dart
import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('positive MAL mapping never expires while negative mapping expires after 7 days', () async {
    var now = DateTime.utc(2026, 12, 23);
    final repo = SkipCacheRepository(db, now: () => now);

    expect(await repo.readMalId(400602), isNull);

    await repo.saveMalId(400602, 52991);
    await repo.saveMalId(999999, null);

    expect((await repo.readMalId(400602))?.malId, 52991);
    final negFresh = await repo.readMalId(999999);
    expect(negFresh, isNotNull);
    expect(negFresh!.malId, isNull);

    // Advance 8 days -> negative expires, positive remains valid.
    now = now.add(const Duration(days: 8));
    expect((await repo.readMalId(400602))?.malId, 52991);
    expect(await repo.readMalId(999999), isNull);

    // Advance 400 days -> positive still valid.
    now = now.add(const Duration(days: 400));
    expect((await repo.readMalId(400602))?.malId, 52991);
  });

  test('non-empty skip intervals expire after 30d and empty intervals after 3d', () async {
    var now = DateTime.utc(2026, 12, 23);
    final repo = SkipCacheRepository(db, now: () => now);

    const sample = [
      CloudSkipInterval(
        id: 'op-1',
        kind: SkipSegmentKind.opening,
        start: Duration(seconds: 40),
        end: Duration(seconds: 130),
        episodeLengthSec: 1420,
      ),
    ];

    await repo.saveSkipIntervals(52991, '1', sample);
    await repo.saveSkipIntervals(52991, '2', const []);

    expect(await repo.readSkipIntervals(52991, '1'), hasLength(1));
    expect(await repo.readSkipIntervals(52991, '2'), isEmpty);

    // After 4 days: empty entry ('2') expires -> null, non-empty ('1') remains.
    now = now.add(const Duration(days: 4));
    expect(await repo.readSkipIntervals(52991, '1'), hasLength(1));
    expect(await repo.readSkipIntervals(52991, '2'), isNull);

    // After 31 total days: non-empty ('1') also expires -> null.
    now = now.add(const Duration(days: 27));
    expect(await repo.readSkipIntervals(52991, '1'), isNull);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/play/skip_cache_repository_test.dart`
Expected: FAIL with missing `lib/data/play/skip_cache_repository.dart`.

- [ ] **Step 3: Update `lib/data/local_database.dart`, implement `lib/data/play/skip_cache_repository.dart`, and run `build_runner`**

In `lib/data/local_database.dart`:
1. Add the two new table classes right below `MikanSubjectMappings`:

```dart
/// Cached Bangumi subjectId -> MyAnimeList malId resolution used by Aniskip.
/// A null [malId] records a confirmed negative lookup (7-day TTL).
class MalSubjectMappings extends Table {
  IntColumn get subjectId => integer()();
  IntColumn get malId => integer().nullable()();
  DateTimeColumn get resolvedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {subjectId};
}

/// Cached Aniskip v2 skip intervals keyed by (malId, episodeNumber).
class EpisodeSkipCache extends Table {
  IntColumn get malId => integer()();
  TextColumn get episodeNumber => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {malId, episodeNumber};
}
```

2. Add `MalSubjectMappings` and `EpisodeSkipCache` to `@DriftDatabase(tables: [...])`:

```dart
@DriftDatabase(
  tables: [
    Subjects,
    Episodes,
    SubjectCollections,
    SearchHistory,
    SubjectImageCache,
    MikanSubjectMappings,
    MalSubjectMappings,
    EpisodeSkipCache,
    DownloadedEpisodes,
  ],
)
```

3. Update `schemaVersion` from `5` to `6` and add `if (from < 6)` inside `onUpgrade`:

```dart
  @override
  int get schemaVersion => 6;
```

```dart
      if (from < 6) {
        await m.createTable(malSubjectMappings);
        await m.createTable(episodeSkipCache);
      }
```

Create `lib/data/play/skip_cache_repository.dart`:

```dart
// lib/data/play/skip_cache_repository.dart
import 'dart:convert';

import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'skip_cache_repository.g.dart';

class MalLookupCacheEntry {
  const MalLookupCacheEntry({required this.malId});

  final int? malId;
}

class SkipCacheRepository {
  SkipCacheRepository(this._db, {DateTime Function() now = DateTime.now})
    : _now = now;

  static const Duration negativeMalTtl = Duration(days: 7);
  static const Duration positiveSkipTtl = Duration(days: 30);
  static const Duration emptySkipTtl = Duration(days: 3);

  final AppDatabase _db;
  final DateTime Function() _now;

  Future<MalLookupCacheEntry?> readMalId(int subjectId) async {
    final row = await (_db.select(
      _db.malSubjectMappings,
    )..where((t) => t.subjectId.equals(subjectId))).getSingleOrNull();
    if (row == null) return null;
    if (row.malId == null &&
        _now().difference(row.resolvedAt) > negativeMalTtl) {
      return null;
    }
    return MalLookupCacheEntry(malId: row.malId);
  }

  Future<void> saveMalId(int subjectId, int? malId) async {
    await _db
        .into(_db.malSubjectMappings)
        .insertOnConflictUpdate(
          MalSubjectMappingsCompanion.insert(
            subjectId: Value(subjectId),
            malId: Value(malId),
            resolvedAt: _now(),
          ),
        );
  }

  Future<List<CloudSkipInterval>?> readSkipIntervals(
    int malId,
    String episodeNumber,
  ) async {
    final row = await (_db.select(_db.episodeSkipCache)
          ..where(
            (t) =>
                t.malId.equals(malId) & t.episodeNumber.equals(episodeNumber),
          ))
        .getSingleOrNull();
    if (row == null) return null;

    List<CloudSkipInterval> intervals;
    try {
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is! List) return null;
      intervals = decoded
          .whereType<Map>()
          .map(
            (item) => CloudSkipInterval.fromJson(
              Map<String, dynamic>.from(item),
            ),
          )
          .toList();
    } catch (_) {
      return null;
    }

    final ttl = intervals.isEmpty ? emptySkipTtl : positiveSkipTtl;
    if (_now().difference(row.fetchedAt) > ttl) {
      return null;
    }
    return intervals;
  }

  Future<void> saveSkipIntervals(
    int malId,
    String episodeNumber,
    List<CloudSkipInterval> intervals,
  ) async {
    final encoded = jsonEncode(intervals.map((e) => e.toJson()).toList());
    await _db
        .into(_db.episodeSkipCache)
        .insertOnConflictUpdate(
          EpisodeSkipCacheCompanion.insert(
            malId: malId,
            episodeNumber: episodeNumber,
            payloadJson: encoded,
            fetchedAt: _now(),
          ),
        );
  }
}

@riverpod
SkipCacheRepository skipCacheRepository(Ref ref) {
  return SkipCacheRepository(ref.watch(appDatabaseProvider));
}
```

Run codegen:
`dart run build_runner build --delete-conflicting-outputs`

- [ ] **Step 4: Run test and analyzer to verify they pass**

Run: `flutter test test/data/play/skip_cache_repository_test.dart && flutter analyze lib/data/local_database.dart lib/data/play/skip_cache_repository.dart`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/data/local_database.dart lib/data/local_database.g.dart lib/data/play/skip_cache_repository.dart lib/data/play/skip_cache_repository.g.dart test/data/play/skip_cache_repository_test.dart && rtk git commit -m "feat(data): add Drift v6 MAL/Aniskip cache tables and SkipCacheRepository"
```

---

### Task 5: `AniListMalMapper` & `AniskipApi` Cloud Clients

**Files:**
- Create: `lib/data/play/anilist_mal_mapper.dart` (+ generated `lib/data/play/anilist_mal_mapper.g.dart`)
- Create: `lib/data/play/aniskip_api.dart` (+ generated `lib/data/play/aniskip_api.g.dart`)
- Test: `test/data/play/anilist_mal_mapper_test.dart`
- Test: `test/data/play/aniskip_api_test.dart`

**Interfaces:**
- Consumes: `SubjectDetail` from `lib/data/subject/subject_models.dart`, `CloudSkipInterval` and `SkipSegmentKind` from `lib/domain/play/skip_segment.dart`, `dio`.
- Produces:
  - `class AniListMalMapper { AniListMalMapper({Dio? dio}); static const int acceptanceScore = 65; Future<int?> resolveMalId(SubjectDetail subject); }`
  - `@riverpod AniListMalMapper aniListMalMapper(Ref ref)`
  - `String? normalizeAniskipEpisodeNumber(num? sort)`
  - `class AniskipApi { AniskipApi({Dio? dio}); Future<List<CloudSkipInterval>> fetchSkipIntervals({required int malId, required String episodeNumber}); }`
  - `@riverpod AniskipApi aniskipApi(Ref ref)`

- [ ] **Step 1: Write the failing tests in `test/data/play/anilist_mal_mapper_test.dart` and `test/data/play/aniskip_api_test.dart`**

Create `test/data/play/anilist_mal_mapper_test.dart`:

```dart
// test/data/play/anilist_mal_mapper_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:animeko_flutter/data/play/anilist_mal_mapper.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  test('disambiguates Season 1 vs Season 2 vs ONA using airDate and format', () async {
    final dio = Dio()
      ..httpClientAdapter = _StubAdapter((_) {
        return _jsonBody({
          'data': {
            'Page': {
              'media': [
                {
                  'idMal': 59978,
                  'format': 'TV',
                  'episodes': 24,
                  'startDate': {'year': 2026, 'month': 1, 'day': 16},
                  'title': {
                    'native': '葬送のフリーレン 第2期',
                    'romaji': 'Sousou no Frieren 2nd Season',
                    'english': 'Frieren: Beyond Journey’s End Season 2',
                  },
                  'synonyms': [],
                },
                {
                  'idMal': 56885,
                  'format': 'ONA',
                  'episodes': 11,
                  'startDate': {'year': 2023, 'month': 10, 'day': 11},
                  'title': {
                    'native': '葬送のフリーレン ～●●の魔法～',
                    'romaji': 'Sousou no Frieren: ●● no Mahou',
                    'english': null,
                  },
                  'synonyms': [],
                },
                {
                  'idMal': 52991,
                  'format': 'TV',
                  'episodes': 28,
                  'startDate': {'year': 2023, 'month': 9, 'day': 29},
                  'title': {
                    'native': '葬送のフリーレン',
                    'romaji': 'Sousou no Frieren',
                    'english': 'Frieren: Beyond Journey’s End',
                  },
                  'synonyms': [],
                },
              ],
            },
          },
        });
      });

    final mapper = AniListMalMapper(dio: dio);
    const s1 = SubjectDetail(
      id: 400602,
      name: '葬送のフリーレン',
      nameCn: '葬送的芙莉莲',
      summary: '',
      imageUrl: '',
      airDate: '2023-09-29',
      episodes: 28,
      platform: 'TV',
    );

    expect(await mapper.resolveMalId(s1), 52991);
  });

  test('falls back to alias search when primary title yields empty and rejects <65 score', () async {
    final queries = <String>[];
    final dio = Dio()
      ..httpClientAdapter = _StubAdapter((options) {
        final body = options.data is Map
            ? Map<String, dynamic>.from(options.data as Map)
            : jsonDecode(options.data as String) as Map<String, dynamic>;
        final search = (body['variables'] as Map)['search'] as String;
        queries.add(search);
        if (search == 'Unindexed Original Title') {
          return _jsonBody({
            'data': {
              'Page': {'media': []},
            },
          });
        }
        return _jsonBody({
          'data': {
            'Page': {
              'media': [
                {
                  'idMal': 12345,
                  'format': 'MOVIE', // Mismatches TV subject -> hard rejected
                  'episodes': 1,
                  'startDate': {'year': 2024, 'month': 4, 'day': 1},
                  'title': {
                    'native': 'Alias Title',
                    'romaji': 'Alias Title',
                    'english': null,
                  },
                  'synonyms': [],
                },
              ],
            },
          },
        });
      });

    final mapper = AniListMalMapper(dio: dio);
    const subject = SubjectDetail(
      id: 100,
      name: 'Unindexed Original Title',
      nameCn: '中文译名',
      aliases: ['Alias Title'],
      summary: '',
      imageUrl: '',
      airDate: '2024-04-01',
      platform: 'TV',
    );

    expect(await mapper.resolveMalId(subject), isNull);
    expect(queries, hasLength(2));
  });
}
```

Create `test/data/play/aniskip_api_test.dart`:

```dart
// test/data/play/aniskip_api_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('normalizeAniskipEpisodeNumber formats integers and decimals cleanly', () {
    expect(normalizeAniskipEpisodeNumber(null), isNull);
    expect(normalizeAniskipEpisodeNumber(0), isNull);
    expect(normalizeAniskipEpisodeNumber(-1), isNull);
    expect(normalizeAniskipEpisodeNumber(1), '1');
    expect(normalizeAniskipEpisodeNumber(12.0), '12');
    expect(normalizeAniskipEpisodeNumber(12.5), '12.5');
  });

  test('parses op, mixed-ed, and recap intervals and handles 404 as empty list', () async {
    var return404 = false;
    final dio = Dio()
      ..httpClientAdapter = _StubAdapter((_) {
        if (return404) {
          return ResponseBody.fromString(
            jsonEncode({'found': false, 'results': []}),
            404,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString(
          jsonEncode({
            'found': true,
            'results': [
              {
                'interval': {'startTime': 42.5, 'endTime': 132.5},
                'skipType': 'op',
                'skipId': 'op-uuid',
                'episodeLength': 1420.0,
              },
              {
                'interval': {'startTime': 1310.0, 'endTime': 1400.0},
                'skipType': 'mixed-ed',
                'skipId': 'ed-uuid',
                'episodeLength': 1420.0,
              },
              {
                'interval': {'startTime': 5.0, 'endTime': 40.0},
                'skipType': 'recap',
                'skipId': 'recap-uuid',
                'episodeLength': 1420.0,
              },
            ],
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

    final api = AniskipApi(dio: dio);
    final intervals = await api.fetchSkipIntervals(
      malId: 52991,
      episodeNumber: '1',
    );
    expect(intervals, hasLength(3));
    expect(intervals[0].kind, SkipSegmentKind.opening);
    expect(intervals[0].start, const Duration(milliseconds: 42500));
    expect(intervals[1].kind, SkipSegmentKind.ending);
    expect(intervals[2].kind, SkipSegmentKind.recap);

    return404 = true;
    final notFound = await api.fetchSkipIntervals(
      malId: 52991,
      episodeNumber: '99',
    );
    expect(notFound, isEmpty);
  });
}
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/data/play/anilist_mal_mapper_test.dart test/data/play/aniskip_api_test.dart`
Expected: FAIL with missing `lib/data/play/anilist_mal_mapper.dart` and `lib/data/play/aniskip_api.dart`.

- [ ] **Step 3: Implement `lib/data/play/anilist_mal_mapper.dart` and `lib/data/play/aniskip_api.dart` and run `build_runner`**

Create `lib/data/play/anilist_mal_mapper.dart`:

```dart
// lib/data/play/anilist_mal_mapper.dart
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'anilist_mal_mapper.g.dart';

const String _aniListGraphQlQuery = r'''
query ($search: String) {
  Page(perPage: 8) {
    media(search: $search, type: ANIME) {
      idMal
      format
      episodes
      startDate { year month day }
      title { native romaji english }
      synonyms
    }
  }
}
''';

class AniListMalMapper {
  AniListMalMapper({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://graphql.anilist.co',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            ),
          );

  static const int acceptanceScore = 65;

  final Dio _dio;

  Future<int?> resolveMalId(SubjectDetail subject) async {
    final searchTerms = <String>[
      if (subject.name.trim().isNotEmpty) subject.name.trim(),
      ...subject.aliases.map((a) => a.trim()).where((a) => a.isNotEmpty),
      if (subject.nameCn.trim().isNotEmpty) subject.nameCn.trim(),
    ];

    final tried = <String>{};
    for (final term in searchTerms) {
      if (!tried.add(term)) continue;
      final candidates = await _queryCandidates(term);
      final bestMalId = _pickBestCandidate(subject, candidates);
      if (bestMalId != null) return bestMalId;
      if (tried.length >= 2) break;
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _queryCandidates(String search) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '',
      data: <String, dynamic>{
        'query': _aniListGraphQlQuery,
        'variables': <String, dynamic>{'search': search},
      },
    );
    final media = response.data?['data']?['Page']?['media'];
    if (media is! List) return const [];
    return media
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
  }

  int? _pickBestCandidate(
    SubjectDetail subject,
    List<Map<String, dynamic>> candidates,
  ) {
    final subjectAirDate = _parseAirDate(subject.airDate);
    final subjectTitles = <String>{
      _normalizeTitle(subject.name),
      _normalizeTitle(subject.nameCn),
      ...subject.aliases.map(_normalizeTitle),
    }..removeWhere((t) => t.isEmpty);

    int bestScore = -1;
    int? bestMalId;

    for (final candidate in candidates) {
      final malId = (candidate['idMal'] as num?)?.toInt();
      if (malId == null || malId <= 0) continue;

      final format = (candidate['format'] as String?)?.toUpperCase();
      if (_isHardFormatMismatch(subject.platform, format)) continue;

      final startMap = candidate['startDate'] is Map
          ? Map<String, dynamic>.from(candidate['startDate'] as Map)
          : const <String, dynamic>{};
      final cYear = (startMap['year'] as num?)?.toInt();
      final cMonth = (startMap['month'] as num?)?.toInt();
      final cDay = (startMap['day'] as num?)?.toInt();

      var dateScore = 0;
      if (subjectAirDate != null && cYear != null) {
        if (cMonth != null && cDay != null) {
          final cDate = DateTime.utc(cYear, cMonth, cDay);
          final diffDays = subjectAirDate.difference(cDate).inDays.abs();
          if (diffDays > 60) continue;
          if (diffDays <= 7) {
            dateScore = 35;
          } else if (diffDays <= 45) {
            dateScore = 25;
          } else if (subjectAirDate.year == cYear &&
              subjectAirDate.month == cMonth) {
            dateScore = 20;
          }
        } else {
          if ((subjectAirDate.year - cYear).abs() > 1) continue;
          if (subjectAirDate.year == cYear &&
              cMonth != null &&
              subjectAirDate.month == cMonth) {
            dateScore = 20;
          }
        }
      }

      final titleScore = _scoreTitles(subjectTitles, candidate);
      final formatScore = _matchesFormat(subject.platform, format) ? 10 : 0;
      final candidateEpisodes = (candidate['episodes'] as num?)?.toInt();
      final episodeScore =
          (subject.episodes != null &&
              subject.episodes! > 0 &&
              candidateEpisodes == subject.episodes)
          ? 5
          : 0;

      final total = titleScore + dateScore + formatScore + episodeScore;
      if (total > bestScore) {
        bestScore = total;
        bestMalId = malId;
      }
    }

    return bestScore >= acceptanceScore ? bestMalId : null;
  }

  int _scoreTitles(
    Set<String> subjectTitles,
    Map<String, dynamic> candidate,
  ) {
    if (subjectTitles.isEmpty) return 0;
    final titleMap = candidate['title'] is Map
        ? Map<String, dynamic>.from(candidate['title'] as Map)
        : const <String, dynamic>{};
    final synonyms = candidate['synonyms'] is List
        ? (candidate['synonyms'] as List).whereType<String>()
        : const <String>[];

    final candidateTitles = <String>{
      _normalizeTitle(titleMap['native'] as String? ?? ''),
      _normalizeTitle(titleMap['romaji'] as String? ?? ''),
      _normalizeTitle(titleMap['english'] as String? ?? ''),
      ...synonyms.map(_normalizeTitle),
    }..removeWhere((t) => t.isEmpty);

    for (final sTitle in subjectTitles) {
      if (candidateTitles.contains(sTitle)) return 50;
    }

    for (final sTitle in subjectTitles) {
      for (final cTitle in candidateTitles) {
        final shorter = sTitle.length <= cTitle.length ? sTitle : cTitle;
        final longer = sTitle.length <= cTitle.length ? cTitle : sTitle;
        if (shorter.length >= 4 &&
            longer.contains(shorter) &&
            shorter.length / longer.length >= 0.8) {
          return 30;
        }
      }
    }
    return 0;
  }

  bool _isHardFormatMismatch(String? bangumiPlatform, String? aniListFormat) {
    if (bangumiPlatform == null || aniListFormat == null) return false;
    final isBangumiMovie = bangumiPlatform == '剧场版';
    final isAniListMovie = aniListFormat == 'MOVIE';
    return isBangumiMovie != isAniListMovie;
  }

  bool _matchesFormat(String? bangumiPlatform, String? aniListFormat) {
    if (bangumiPlatform == null || aniListFormat == null) return false;
    return switch (bangumiPlatform) {
      'TV' => aniListFormat == 'TV' || aniListFormat == 'TV_SHORT',
      'OVA' => aniListFormat == 'OVA' || aniListFormat == 'SPECIAL',
      'Web' => aniListFormat == 'ONA',
      '剧场版' => aniListFormat == 'MOVIE',
      _ => false,
    };
  }

  DateTime? _parseAirDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  String _normalizeTitle(String raw) {
    return raw
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');
  }
}

@riverpod
AniListMalMapper aniListMalMapper(Ref ref) {
  return AniListMalMapper();
}
```

Create `lib/data/play/aniskip_api.dart`:

```dart
// lib/data/play/aniskip_api.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'aniskip_api.g.dart';

String? normalizeAniskipEpisodeNumber(num? sort) {
  if (sort == null) return null;
  final value = sort.toDouble();
  if (!value.isFinite || value <= 0) return null;
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class AniskipApi {
  AniskipApi({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://api.aniskip.com',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            ),
          );

  final Dio _dio;

  Future<List<CloudSkipInterval>> fetchSkipIntervals({
    required int malId,
    required String episodeNumber,
  }) async {
    final encodedEpisode = Uri.encodeComponent(episodeNumber);
    final url =
        '/v2/skip-times/$malId/$encodedEpisode'
        '?types[]=op&types[]=mixed-op&types[]=ed&types[]=mixed-ed&types[]=recap'
        '&episodeLength=0';

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        url,
        options: Options(
          validateStatus: (status) =>
              status != null && ((status >= 200 && status < 300) || status == 404),
        ),
      );
      if (response.statusCode == 404) return const [];
      final data = response.data;
      if (data == null || data['found'] != true) return const [];
      final rawResults = data['results'];
      if (rawResults is! List) return const [];

      final intervals = <CloudSkipInterval>[];
      for (final raw in rawResults) {
        if (raw is! Map) continue;
        final intervalMap = raw['interval'];
        if (intervalMap is! Map) continue;
        final startSec = (intervalMap['startTime'] as num?)?.toDouble();
        final endSec = (intervalMap['endTime'] as num?)?.toDouble();
        if (startSec == null || endSec == null || endSec <= startSec) continue;

        final skipType = (raw['skipType'] as String?)?.toLowerCase() ?? '';
        final kind = switch (skipType) {
          'op' || 'mixed-op' => SkipSegmentKind.opening,
          'ed' || 'mixed-ed' => SkipSegmentKind.ending,
          'recap' => SkipSegmentKind.recap,
          _ => null,
        };
        if (kind == null) continue;

        intervals.add(
          CloudSkipInterval(
            id: (raw['skipId'] as String?) ?? '',
            kind: kind,
            start: Duration(milliseconds: (startSec * 1000).round()),
            end: Duration(milliseconds: (endSec * 1000).round()),
            episodeLengthSec:
                (raw['episodeLength'] as num?)?.toDouble() ?? 0.0,
          ),
        );
      }
      return intervals;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const [];
      rethrow;
    }
  }
}

@riverpod
AniskipApi aniskipApi(Ref ref) {
  return AniskipApi();
}
```

Run codegen:
`dart run build_runner build --delete-conflicting-outputs`

- [ ] **Step 4: Run tests and analyzer to verify they pass**

Run: `flutter test test/data/play/anilist_mal_mapper_test.dart test/data/play/aniskip_api_test.dart && flutter analyze lib/data/play/`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/data/play/anilist_mal_mapper.dart lib/data/play/anilist_mal_mapper.g.dart lib/data/play/aniskip_api.dart lib/data/play/aniskip_api.g.dart test/data/play/anilist_mal_mapper_test.dart test/data/play/aniskip_api_test.dart && rtk git commit -m "feat(data): add AniListMalMapper and AniskipApi clients"
```

---

### Task 6: Playback Preferences (`autoSkipOp`, `autoSkipEd`, Per-Subject OP Span) & Settings UI

**Files:**
- Modify: `lib/data/settings/playback_preferences_storage.dart` (lines 70-165)
- Modify: `lib/ui/settings/playback_preferences_sheet.dart` (lines 280-310)
- Modify: `test/data/settings/playback_preferences_storage_test.dart`
- Modify: `test/ui/settings/playback_preferences_sheet_test.dart`

**Interfaces:**
- Consumes: `SharedPreferences`, `PlaybackPreferencesStorage` (`playbackPreferencesStorageProvider`).
- Produces on `PlaybackPreferencesStorage`:
  - `bool get autoSkipOp` / `bool getAutoSkipOp()` / `Future<void> setAutoSkipOp(bool enabled)` (`playback_pref_auto_skip_op`, default `false`)
  - `bool get autoSkipEd` / `bool getAutoSkipEd()` / `Future<void> setAutoSkipEd(bool enabled)` (`playback_pref_auto_skip_ed`, default `false`)
  - `int getSubjectOpSpanSec(int subjectId)` (`playback_pref_op_span_$subjectId`, default `85`, clamped `30..180`)
  - `Future<void> setSubjectOpSpanSec(int subjectId, int seconds)` (clamped `30..180`)
- Produces in `PlaybackPreferencesSection`:
  - `SwitchListTile` `Key('settings-auto-skip-op')` (`自动跳过片头 (OP)`)
  - `SwitchListTile` `Key('settings-auto-skip-ed')` (`自动跳过片尾 (ED)`)

- [ ] **Step 1: Add failing tests to `test/data/settings/playback_preferences_storage_test.dart` and `test/ui/settings/playback_preferences_sheet_test.dart`**

Append to `test/data/settings/playback_preferences_storage_test.dart` inside `main()`:

```dart
  group('autoSkipOp, autoSkipEd, and per-subject OP span', () {
    test('defaults autoSkipOp/Ed to false and subject OP span to 85s', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);

      expect(storage.autoSkipOp, isFalse);
      expect(storage.autoSkipEd, isFalse);
      expect(storage.getSubjectOpSpanSec(400602), 85);

      await storage.setAutoSkipOp(true);
      await storage.setAutoSkipEd(true);
      await storage.setSubjectOpSpanSec(400602, 92);
      expect(storage.autoSkipOp, isTrue);
      expect(storage.autoSkipEd, isTrue);
      expect(storage.getSubjectOpSpanSec(400602), 92);

      // Clamps out-of-range OP spans to 30..180s.
      await storage.setSubjectOpSpanSec(400602, 10);
      expect(storage.getSubjectOpSpanSec(400602), 30);
      await storage.setSubjectOpSpanSec(400602, 400);
      expect(storage.getSubjectOpSpanSec(400602), 180);
    });
  });
```

In `test/ui/settings/playback_preferences_sheet_test.dart`, add assertions inside the `PlaybackPreferencesSection renders stored values and persists changes` test right after the `自动连播下一集` check:

```dart
      // Toggle auto-skip OP and auto-skip ED on.
      expect(storage.autoSkipOp, isFalse);
      expect(storage.autoSkipEd, isFalse);
      await tester.tap(find.byKey(const Key('settings-auto-skip-op')));
      await tester.pumpAndSettle();
      expect(storage.autoSkipOp, isTrue);

      await tester.tap(find.byKey(const Key('settings-auto-skip-ed')));
      await tester.pumpAndSettle();
      expect(storage.autoSkipEd, isTrue);
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/data/settings/playback_preferences_storage_test.dart test/ui/settings/playback_preferences_sheet_test.dart`
Expected: FAIL with missing `autoSkipOp`, `autoSkipEd`, `getSubjectOpSpanSec`, and `settings-auto-skip-op`.

- [ ] **Step 3: Implement storage methods and settings switches**

In `lib/data/settings/playback_preferences_storage.dart`, add constants and methods alongside `_autoPlayNextKey`:

```dart
  static const _autoSkipOpKey = 'playback_pref_auto_skip_op';
  static const _autoSkipEdKey = 'playback_pref_auto_skip_ed';
  static const _subjectOpSpanPrefix = 'playback_pref_op_span_';
```

```dart
  bool get autoSkipOp => getAutoSkipOp();

  bool getAutoSkipOp() => _prefs.getBool(_autoSkipOpKey) ?? false;

  Future<void> setAutoSkipOp(bool enabled) async {
    await _prefs.setBool(_autoSkipOpKey, enabled);
  }

  bool get autoSkipEd => getAutoSkipEd();

  bool getAutoSkipEd() => _prefs.getBool(_autoSkipEdKey) ?? false;

  Future<void> setAutoSkipEd(bool enabled) async {
    await _prefs.setBool(_autoSkipEdKey, enabled);
  }

  int getSubjectOpSpanSec(int subjectId) {
    final stored = _prefs.getInt('$_subjectOpSpanPrefix$subjectId');
    if (stored == null) return 85;
    return stored.clamp(30, 180);
  }

  Future<void> setSubjectOpSpanSec(int subjectId, int seconds) async {
    await _prefs.setInt(
      '$_subjectOpSpanPrefix$subjectId',
      seconds.clamp(30, 180),
    );
  }
```

In `lib/ui/settings/playback_preferences_sheet.dart`, add the two `SwitchListTile` entries directly below the `自动连播下一集` `SwitchListTile`:

```dart
        SwitchListTile(
          key: const Key('settings-auto-skip-op'),
          title: const Text('自动跳过片头 (OP)'),
          subtitle: const Text('识别到片头区间时自动跳过（关闭时显示浮动跳过按钮）'),
          value: storage.autoSkipOp,
          onChanged: (value) async {
            await storage.setAutoSkipOp(value);
            if (mounted) setState(() {});
          },
        ),
        SwitchListTile(
          key: const Key('settings-auto-skip-ed'),
          title: const Text('自动跳过片尾 (ED)'),
          subtitle: const Text('自动跳过片尾并智能保留片尾彩蛋（C-Part）'),
          value: storage.autoSkipEd,
          onChanged: (value) async {
            await storage.setAutoSkipEd(value);
            if (mounted) setState(() {});
          },
        ),
```

- [ ] **Step 4: Run tests and analyzer to verify they pass**

Run: `flutter test test/data/settings/playback_preferences_storage_test.dart test/ui/settings/playback_preferences_sheet_test.dart && flutter analyze lib/data/settings/playback_preferences_storage.dart lib/ui/settings/playback_preferences_sheet.dart`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/data/settings/playback_preferences_storage.dart lib/ui/settings/playback_preferences_sheet.dart test/data/settings/playback_preferences_storage_test.dart test/ui/settings/playback_preferences_sheet_test.dart && rtk git commit -m "feat(settings): add auto-skip OP/ED toggles and per-subject OP span storage"
```

---

### Task 7: `EpisodeSkipController` Orchestrating L1 + L2 + L3

**Files:**
- Create: `lib/domain/play/episode_skip_controller.dart` (+ generated `lib/domain/play/episode_skip_controller.g.dart`)
- Test: `test/domain/play/episode_skip_controller_test.dart`

**Interfaces:**
- Consumes:
  - `SkipCacheRepository` (`skipCacheRepositoryProvider`) from `lib/data/play/skip_cache_repository.dart`
  - `AniListMalMapper` (`aniListMalMapperProvider`) from `lib/data/play/anilist_mal_mapper.dart`
  - `AniskipApi` (`aniskipApiProvider`) from `lib/data/play/aniskip_api.dart`
  - `PlaybackPreferencesStorage` (`playbackPreferencesStorageProvider`) from `lib/data/settings/playback_preferences_storage.dart`
  - `subjectDetailControllerProvider` from `lib/domain/subject/subject_detail_controller.dart`
  - `parseMpvChapterList` from `lib/domain/play/mpv_chapter_parser.dart`
  - `SkipSegmentResolver` from `lib/domain/play/skip_segment_resolver.dart`
- Produces:
  - `@riverpod class EpisodeSkipController extends _$EpisodeSkipController` (`EpisodeSkipPlan build({required int subjectId, String? episodeNumber})`)
  - `void updateMpvChapters(dynamic rawChapters, {required Duration duration})`
  - `void updateDuration(Duration duration)`

- [ ] **Step 1: Write the failing test in `test/domain/play/episode_skip_controller_test.dart`**

```dart
// test/domain/play/episode_skip_controller_test.dart
import 'dart:convert';

import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/play/anilist_mal_mapper.dart';
import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/play/episode_skip_controller.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/subject/subject_detail_controller.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubSubjectDetailController extends SubjectDetailController {
  _StubSubjectDetailController(this._detail);

  final SubjectDetail _detail;

  @override
  Future<SubjectDetail> build({required int subjectId}) async => _detail;
}

class _FakeMalMapper extends AniListMalMapper {
  _FakeMalMapper(this._malId);

  final int? _malId;
  int calls = 0;

  @override
  Future<int?> resolveMalId(SubjectDetail subject) async {
    calls++;
    return _malId;
  }
}

class _FakeAniskipApi extends AniskipApi {
  _FakeAniskipApi(this._intervals);

  final List<CloudSkipInterval> _intervals;
  int calls = 0;

  @override
  Future<List<CloudSkipInterval>> fetchSkipIntervals({
    required int malId,
    required String episodeNumber,
  }) async {
    calls++;
    return _intervals;
  }
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('loads cloud intervals, caches MAL + skip times, and remembers subject OP span', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final prefsStorage = PlaybackPreferencesStorage(prefs);
    final cacheRepo = SkipCacheRepository(db);
    final fakeMapper = _FakeMalMapper(52991);
    final fakeAniskip = _FakeAniskipApi(const [
      CloudSkipInterval(
        id: 'cloud-op',
        kind: SkipSegmentKind.opening,
        start: Duration(seconds: 40),
        end: Duration(seconds: 132), // 92s span
        episodeLengthSec: 1420,
      ),
      CloudSkipInterval(
        id: 'cloud-ed',
        kind: SkipSegmentKind.ending,
        start: Duration(seconds: 1310),
        end: Duration(seconds: 1400),
        episodeLengthSec: 1420,
      ),
    ]);

    const detail = SubjectDetail(
      id: 400602,
      name: '葬送のフリーレン',
      nameCn: '葬送的芙莉莲',
      summary: '',
      imageUrl: '',
      airDate: '2023-09-29',
      platform: 'TV',
    );

    final container = ProviderContainer(
      overrides: [
        skipCacheRepositoryProvider.overrideWithValue(cacheRepo),
        aniListMalMapperProvider.overrideWithValue(fakeMapper),
        aniskipApiProvider.overrideWithValue(fakeAniskip),
        playbackPreferencesStorageProvider.overrideWith(
          (ref) async => prefsStorage,
        ),
        subjectDetailControllerProvider(subjectId: 400602).overrideWith(
          () => _StubSubjectDetailController(detail),
        ),
      ],
    );
    addTearDown(container.dispose);

    final provider = episodeSkipControllerProvider(
      subjectId: 400602,
      episodeNumber: '1',
    );
    final sub = container.listen(provider, (_, _) {});
    addTearDown(sub.close);

    // Allow async _loadCloudAndPrefs() to settle.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Provide actual duration from mpv so ±12s drift guard validates and OP span saves.
    container
        .read(provider.notifier)
        .updateDuration(const Duration(seconds: 1420));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final plan = container.read(provider);
    expect(plan.opening?.source, SkipSegmentSource.aniskip);
    expect(plan.opening?.canAutoSkip, isTrue);
    expect(plan.ending?.source, SkipSegmentSource.aniskip);
    expect(prefsStorage.getSubjectOpSpanSec(400602), 92);
    expect(fakeMapper.calls, 1);
    expect(fakeAniskip.calls, 1);

    // Providing an L1 mpv OP chapter overrides L2 OP while keeping L2 ED.
    container.read(provider.notifier).updateMpvChapters(
      jsonEncode([
        {'title': 'OP', 'time': 38.0},
        {'title': 'Main', 'time': 128.0},
      ]),
      duration: const Duration(seconds: 1420),
    );

    final merged = container.read(provider);
    expect(merged.opening?.source, SkipSegmentSource.mpvChapter);
    expect(merged.opening?.start, const Duration(seconds: 38));
    expect(merged.ending?.source, SkipSegmentSource.aniskip);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/play/episode_skip_controller_test.dart`
Expected: FAIL with missing `lib/domain/play/episode_skip_controller.dart`.

- [ ] **Step 3: Implement `lib/domain/play/episode_skip_controller.dart` and run `build_runner`**

```dart
// lib/domain/play/episode_skip_controller.dart
import 'dart:async';

import 'package:animeko_flutter/data/play/anilist_mal_mapper.dart';
import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/domain/play/mpv_chapter_parser.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/domain/play/skip_segment_resolver.dart';
import 'package:animeko_flutter/domain/subject/subject_detail_controller.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'episode_skip_controller.g.dart';

@riverpod
class EpisodeSkipController extends _$EpisodeSkipController {
  List<ParsedMpvChapter> _chapters = const [];
  List<CloudSkipInterval> _cloudIntervals = const [];
  Duration _duration = Duration.zero;
  int _fallbackOpSpanSec = 85;
  PlaybackPreferencesStorage? _prefs;

  @override
  EpisodeSkipPlan build({
    required int subjectId,
    String? episodeNumber,
  }) {
    _chapters = const [];
    _cloudIntervals = const [];
    _duration = Duration.zero;
    _fallbackOpSpanSec = 85;
    _prefs = null;

    unawaited(_loadCloudAndPrefs(subjectId: subjectId, episodeNumber: episodeNumber));
    return const EpisodeSkipPlan();
  }

  void updateMpvChapters(dynamic rawChapters, {required Duration duration}) {
    if (duration > Duration.zero) {
      _duration = duration;
    }
    _chapters = parseMpvChapterList(rawChapters, duration: _duration);
    _rebuildPlan();
  }

  void updateDuration(Duration duration) {
    if (duration <= Duration.zero || duration == _duration) return;
    _duration = duration;
    _rebuildPlan();
  }

  void _rebuildPlan() {
    if (!ref.mounted) return;
    final nextPlan = SkipSegmentResolver.resolve(
      chapters: _chapters,
      cloudIntervals: _cloudIntervals,
      duration: _duration,
      fallbackOpSpanSec: _fallbackOpSpanSec,
    );
    final op = nextPlan.opening;
    if (op != null && op.canAutoSkip) {
      final spanSec = op.length.inSeconds;
      if (spanSec >= 30 && spanSec <= 180 && spanSec != _fallbackOpSpanSec) {
        _fallbackOpSpanSec = spanSec;
        final prefs = _prefs;
        if (prefs != null) {
          unawaited(prefs.setSubjectOpSpanSec(subjectId, spanSec));
        }
      }
    }
    state = SkipSegmentResolver.resolve(
      chapters: _chapters,
      cloudIntervals: _cloudIntervals,
      duration: _duration,
      fallbackOpSpanSec: _fallbackOpSpanSec,
    );
  }

  Future<void> _loadCloudAndPrefs({
    required int subjectId,
    required String? episodeNumber,
  }) async {
    try {
      final prefs = await ref.read(playbackPreferencesStorageProvider.future);
      if (!ref.mounted) return;
      _prefs = prefs;
      _fallbackOpSpanSec = prefs.getSubjectOpSpanSec(subjectId);
      _rebuildPlan();
    } catch (_) {
      // Ignore storage failure in isolated test harnesses.
    }

    if (subjectId <= 0 || episodeNumber == null || episodeNumber.isEmpty) {
      return;
    }

    try {
      final cache = ref.read(skipCacheRepositoryProvider);
      var malEntry = await cache.readMalId(subjectId);
      if (!ref.mounted) return;

      int? malId;
      if (malEntry != null) {
        malId = malEntry.malId;
      } else {
        final detail = await ref.read(
          subjectDetailControllerProvider(subjectId: subjectId).future,
        );
        if (!ref.mounted) return;
        malId = await ref.read(aniListMalMapperProvider).resolveMalId(detail);
        if (!ref.mounted) return;
        await cache.saveMalId(subjectId, malId);
      }

      if (malId == null || !ref.mounted) return;

      var intervals = await cache.readSkipIntervals(malId, episodeNumber);
      if (!ref.mounted) return;
      if (intervals == null) {
        intervals = await ref.read(aniskipApiProvider).fetchSkipIntervals(
          malId: malId,
          episodeNumber: episodeNumber,
        );
        if (!ref.mounted) return;
        await cache.saveSkipIntervals(malId, episodeNumber, intervals);
      }

      if (!ref.mounted) return;
      _cloudIntervals = intervals;
      _rebuildPlan();
    } catch (_) {
      // Fail open silently: L1 mpv chapters and L3 manual +85s continue working.
    }
  }
}
```

Run codegen:
`dart run build_runner build --delete-conflicting-outputs`

- [ ] **Step 4: Run test and analyzer to verify they pass**

Run: `flutter test test/domain/play/episode_skip_controller_test.dart && flutter analyze lib/domain/play/`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/domain/play/episode_skip_controller.dart lib/domain/play/episode_skip_controller.g.dart test/domain/play/episode_skip_controller_test.dart && rtk git commit -m "feat(play): add EpisodeSkipController orchestrating chapters and Aniskip"
```

---

### Task 8: Seek Bar Highlight Track, Floating Skip/Undo Pill, & `PlayerBottomBar` Wiring

**Files:**
- Create: `lib/ui/player/skip_segment_slider_track.dart`
- Create: `lib/ui/player/skip_segment_overlay_pill.dart`
- Modify: `lib/ui/player/player_bottom_bar.dart` (lines 18-135, 590-620, 730-755)
- Create: `test/ui/player/skip_segment_overlay_pill_test.dart`
- Modify: `test/ui/player/player_bottom_bar_test.dart`

**Interfaces:**
- Consumes: `SkipSegment`, `SkipSegmentKind` from `lib/domain/play/skip_segment.dart`; `ActiveSkipPrompt`, `UndoSkipBanner` from `lib/domain/play/skip_prompt_engine.dart`.
- Produces:
  - `class SkipSegmentSliderTrackShape extends RoundedRectSliderTrackShape` (`const SkipSegmentSliderTrackShape({required List<SkipSegment> segments, required Duration duration})`)
  - `class SkipSegmentOverlayPill extends StatelessWidget` (`const SkipSegmentOverlayPill({super.key, ActiveSkipPrompt? prompt, UndoSkipBanner? undoBanner, required VoidCallback onSkip, required VoidCallback onDismiss, required VoidCallback onUndo})`)
  - New optional parameters on `PlayerBottomBar`:
    - `this.skipSegments = const []` (`List<SkipSegment>`)
    - `this.skipIntroLabel` (`String?`)

- [ ] **Step 1: Write failing widget tests in `test/ui/player/skip_segment_overlay_pill_test.dart` and `test/ui/player/player_bottom_bar_test.dart`**

Create `test/ui/player/skip_segment_overlay_pill_test.dart`:

```dart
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

  testWidgets('renders active skip prompt pill and invokes skip & dismiss callbacks', (
    tester,
  ) async {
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
  });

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
}
```

In `test/ui/player/player_bottom_bar_test.dart`:
1. Import `package:animeko_flutter/domain/play/skip_segment.dart';` and `package:animeko_flutter/ui/player/skip_segment_slider_track.dart';`.
2. Add optional `List<SkipSegment> skipSegments = const []` and `String? skipIntroLabel` parameters to `buildBar(...)` and forward them to `PlayerBottomBar(...)`.
3. Append this test inside `main()`:

```dart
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
    final sliderTheme = tester.widget<SliderTheme>(find.byType(SliderTheme).last);
    expect(sliderTheme.data.trackShape, isA<SkipSegmentSliderTrackShape>());
  });
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/ui/player/skip_segment_overlay_pill_test.dart test/ui/player/player_bottom_bar_test.dart`
Expected: FAIL with missing `skip_segment_overlay_pill.dart`, `skip_segment_slider_track.dart`, and `skipSegments` parameter.

- [ ] **Step 3: Implement `SkipSegmentSliderTrackShape`, `SkipSegmentOverlayPill`, and update `PlayerBottomBar`**

Create `lib/ui/player/skip_segment_slider_track.dart`:

```dart
// lib/ui/player/skip_segment_slider_track.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:flutter/material.dart';

class SkipSegmentSliderTrackShape extends RoundedRectSliderTrackShape {
  const SkipSegmentSliderTrackShape({
    required this.segments,
    required this.duration,
  });

  static const Color openingColor = Color(0xBFFFb300); // 0xFFFFB300 @ 75% alpha
  static const Color endingColor = Color(0xBF26C6DA); // 0xFF26C6DA @ 75% alpha

  final List<SkipSegment> segments;
  final Duration duration;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );

    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0 || segments.isEmpty) return;

    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (trackRect.width <= 0 || trackRect.height <= 0) return;

    final canvas = context.canvas;
    for (final segment in segments) {
      final color = switch (segment.kind) {
        SkipSegmentKind.opening => openingColor,
        SkipSegmentKind.ending => endingColor,
        SkipSegmentKind.recap => null,
      };
      if (color == null) continue;

      final startFrac = (segment.start.inMilliseconds / totalMs).clamp(0.0, 1.0);
      final endFrac = (segment.end.inMilliseconds / totalMs).clamp(0.0, 1.0);
      if (endFrac <= startFrac) continue;

      final left = trackRect.left + trackRect.width * startFrac;
      final right = trackRect.left + trackRect.width * endFrac;
      final rect = Rect.fromLTRB(left, trackRect.top, right, trackRect.bottom);
      final radius = Radius.circular(trackRect.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, radius),
        Paint()..color = color,
      );
    }
  }
}
```

Create `lib/ui/player/skip_segment_overlay_pill.dart`:

```dart
// lib/ui/player/skip_segment_overlay_pill.dart
import 'package:animeko_flutter/domain/play/skip_prompt_engine.dart';
import 'package:flutter/material.dart';

class SkipSegmentOverlayPill extends StatelessWidget {
  const SkipSegmentOverlayPill({
    super.key,
    this.prompt,
    this.undoBanner,
    required this.onSkip,
    required this.onDismiss,
    required this.onUndo,
  });

  final ActiveSkipPrompt? prompt;
  final UndoSkipBanner? undoBanner;
  final VoidCallback onSkip;
  final VoidCallback onDismiss;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    if (undoBanner != null) {
      return Material(
        key: const Key('skip-undo-pill'),
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 6, top: 4, bottom: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fast_forward_rounded,
                size: 16,
                color: Colors.white70,
              ),
              const SizedBox(width: 6),
              Text(
                undoBanner!.message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              TextButton(
                key: const Key('skip-undo-button'),
                onPressed: onUndo,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFFCA28),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  '撤销',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final active = prompt;
    if (active == null || !active.isVisible) {
      return const SizedBox.shrink();
    }

    return Material(
      key: const Key('skip-segment-pill'),
      color: Colors.black.withValues(alpha: 0.78),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onSkip,
            child: Padding(
              padding: const EdgeInsets.only(
                left: 14,
                right: 10,
                top: 8,
                bottom: 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.fast_forward_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    active.action.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            width: 1,
            height: 18,
            color: Colors.white.withValues(alpha: 0.18),
          ),
          InkWell(
            key: const Key('skip-segment-dismiss'),
            onTap: onDismiss,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Icon(Icons.close_rounded, size: 16, color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}
```

In `lib/ui/player/player_bottom_bar.dart`:
1. Import `package:animeko_flutter/domain/play/skip_segment.dart';` and `package:animeko_flutter/ui/player/skip_segment_slider_track.dart';`.
2. Add `this.skipSegments = const []` (`final List<SkipSegment> skipSegments;`) and `this.skipIntroLabel` (`final String? skipIntroLabel;`) to `PlayerBottomBar`.
3. Update the `skip-intro-button` tooltip and text (lines 591-618):

```dart
    final resolvedWideSkipLabel = widget.skipIntroLabel ?? '跳过片头 +85s';
    final resolvedCompactSkipLabel = widget.skipIntroLabel == '跳过片头'
        ? '跳过'
        : '+85s';
```

Use `message: '$resolvedWideSkipLabel (S)'` on `Tooltip` and `Text(isWide ? resolvedWideSkipLabel : resolvedCompactSkipLabel, ...)` inside `TextButton.icon`.
4. Add `trackShape` inside `SliderThemeData` (around line 735):

```dart
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              trackShape: SkipSegmentSliderTrackShape(
                segments: widget.skipSegments,
                duration: widget.duration,
              ),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
```

- [ ] **Step 4: Run tests and analyzer to verify they pass**

Run: `flutter test test/ui/player/skip_segment_overlay_pill_test.dart test/ui/player/player_bottom_bar_test.dart && flutter analyze lib/ui/player/`
Expected: PASS, 0 issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/ui/player/skip_segment_slider_track.dart lib/ui/player/skip_segment_overlay_pill.dart lib/ui/player/player_bottom_bar.dart test/ui/player/skip_segment_overlay_pill_test.dart test/ui/player/player_bottom_bar_test.dart && rtk git commit -m "feat(player): add seek bar OP/ED highlight track and floating skip/undo pill"
```

---

### Task 9: `PlayerScreen` End-to-End Integration & Full Verification

**Files:**
- Modify: `lib/ui/player/player_screen.dart`
- Modify: `test/ui/player/player_screen_test.dart`

**Interfaces:**
- Consumes:
  - `episodeSkipControllerProvider` from `lib/domain/play/episode_skip_controller.dart`
  - `SkipPromptEngine`, `ActiveSkipPrompt`, `UndoSkipBanner` from `lib/domain/play/skip_prompt_engine.dart`
  - `SkipSegment`, `SkipAction`, `SkipActionType`, `EpisodeSkipPlan` from `lib/domain/play/skip_segment.dart`
  - `normalizeAniskipEpisodeNumber` from `lib/data/play/aniskip_api.dart`
  - `SkipSegmentOverlayPill` from `lib/ui/player/skip_segment_overlay_pill.dart`
- Produces: Complete OP/ED detection, timeline visualization, floating prompt/undo pill, keyboard `S` upgrade, and casting-safe execution inside `PlayerScreen`.

- [ ] **Step 1: Add failing integration widget tests to `test/ui/player/player_screen_test.dart`**

Append to `test/ui/player/player_screen_test.dart` inside `main()` (import `dart:convert` and `package:shared_preferences/shared_preferences.dart` if not already imported):

```dart
  group('Auto OP/ED detection and skipping', () {
    testWidgets(
      'displays floating skip pill on entering mpv OP chapter and seeks to OP end on tap',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': false,
          'playback_pref_auto_skip_ed': false,
        });
        final fake = FakePlatformPlayer();
        fake.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Part A', 'time': 120.0},
        ]);

        await tester.pumpWidget(await buildHarness(fakePlayer: fake));
        await tester.pumpAndSettle();

        fake.emitDuration(const Duration(seconds: 1420));
        await tester.pump();

        // During Avant (10s), floating OP pill is NOT shown.
        fake.emitPosition(const Duration(seconds: 10));
        await tester.pump();
        expect(find.byKey(const Key('skip-segment-pill')), findsNothing);

        // Entering OP (31s) reveals floating '跳过片头' pill.
        fake.emitPosition(const Duration(seconds: 31));
        await tester.pump();
        expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);
        expect(find.text('跳过片头'), findsWidgets);

        fake.seeks.clear();
        await tester.tap(
          find.descendant(
            of: find.byKey(const Key('skip-segment-pill')),
            matching: find.text('跳过片头'),
          ),
        );
        await tester.pump();

        expect(fake.seeks, contains(const Duration(seconds: 120)));
      },
    );

    testWidgets(
      'auto-skips OP when autoSkipOp is enabled and supports 5s undo without re-skipping',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': true,
          'playback_pref_auto_skip_ed': false,
        });
        final fake = FakePlatformPlayer();
        fake.properties['chapter-list'] = jsonEncode([
          {'title': 'Avant', 'time': 0.0},
          {'title': 'OP', 'time': 30.0},
          {'title': 'Part A', 'time': 120.0},
        ]);

        await tester.pumpWidget(await buildHarness(fakePlayer: fake));
        await tester.pumpAndSettle();

        fake.emitDuration(const Duration(seconds: 1420));
        fake.emitPosition(const Duration(seconds: 29));
        await tester.pump();

        fake.seeks.clear();
        fake.emitPosition(const Duration(seconds: 31));
        await tester.pump();

        expect(fake.seeks, [const Duration(seconds: 120)]);
        expect(find.byKey(const Key('skip-undo-pill')), findsOneWidget);

        // Tapping undo seeks back to 31s and suppresses re-skipping on subsequent OP ticks.
        fake.seeks.clear();
        await tester.tap(find.byKey(const Key('skip-undo-button')));
        await tester.pump();
        expect(fake.seeks, [const Duration(seconds: 31)]);

        fake.seeks.clear();
        fake.emitPosition(const Duration(seconds: 32));
        await tester.pump();
        expect(fake.seeks, isEmpty);
      },
    );

    testWidgets(
      'preserves C-Part story chapter after ED instead of jumping past episode',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': false,
          'playback_pref_auto_skip_ed': false,
        });
        final fake = FakePlatformPlayer();
        fake.properties['chapter-list'] = jsonEncode([
          {'title': 'Main', 'time': 0.0},
          {'title': 'ED', 'time': 1260.0},
          {'title': 'C-Part', 'time': 1350.0},
        ]);

        await tester.pumpWidget(
          await buildHarness(
            fakePlayer: fake,
            episodes: [
              MergedEpisode(
                sourceId: 'src',
                episode: const MediaEpisode(id: 'ep1', title: '第01话'),
              ),
              MergedEpisode(
                sourceId: 'src',
                episode: const MediaEpisode(id: 'ep2', title: '第02话'),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        fake.emitDuration(const Duration(seconds: 1420));
        fake.emitPosition(const Duration(seconds: 1265));
        await tester.pump();

        expect(find.byKey(const Key('skip-segment-pill')), findsOneWidget);
        expect(find.text('跳过片尾'), findsOneWidget);

        fake.seeks.clear();
        await tester.tap(find.text('跳过片尾'));
        await tester.pump();
        expect(fake.seeks, [const Duration(seconds: 1350)]);
      },
    );
  });
```

- [ ] **Step 2: Run the new `player_screen_test.dart` group to verify it fails**

Run: `flutter test test/ui/player/player_screen_test.dart --plain-name "Auto OP/ED detection and skipping"`
Expected: FAIL because `PlayerScreen` does not yet mount `SkipSegmentOverlayPill` or wire `SkipPromptEngine`.

- [ ] **Step 3: Wire `EpisodeSkipController`, `SkipPromptEngine`, and `SkipSegmentOverlayPill` into `lib/ui/player/player_screen.dart`**

Make the following targeted updates in `lib/ui/player/player_screen.dart`:

1. Add imports at the top of `lib/ui/player/player_screen.dart`:

```dart
import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/domain/play/episode_skip_controller.dart';
import 'package:animeko_flutter/domain/play/skip_prompt_engine.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:animeko_flutter/ui/player/skip_segment_overlay_pill.dart';
```

2. Add state fields to `_PlayerScreenState`:

```dart
  final SkipPromptEngine _skipPromptEngine = SkipPromptEngine();
  ActiveSkipPrompt? _activeSkipPrompt;
  UndoSkipBanner? _undoSkipBanner;
```

3. Add helper `_currentNormalizedEpisodeNumber()` near `_resolveBangumiEpisodeId` (around line 623):

```dart
  String? _currentNormalizedEpisodeNumber() {
    final ep = _currentEpisode.episode;
    if (ep is RssEpisode && ep.episodeNumber != null) {
      return normalizeAniskipEpisodeNumber(ep.episodeNumber);
    }
    final parsed = parseMainEpisodeNumber(_currentEpisode.title);
    if (parsed != null) {
      return normalizeAniskipEpisodeNumber(parsed);
    }
    return normalizeAniskipEpisodeNumber(_activeIndex + 1);
  }

  ({int subjectId, String? episodeNumber}) get _skipProviderArgs => (
    subjectId: widget.subjectId,
    episodeNumber: _currentNormalizedEpisodeNumber(),
  );
```

4. Add helper `_refreshMpvSkipChapters(Duration duration)` and call it from the `_durationSubscription` listener (around line 293) and after `_player.open(...)` in `_openCandidate`:

```dart
  Future<void> _refreshMpvSkipChapters(Duration duration) async {
    if (_isDisposing || !mounted || duration <= Duration.zero) return;
    final args = _skipProviderArgs;
    ref
        .read(
          episodeSkipControllerProvider(
            subjectId: args.subjectId,
            episodeNumber: args.episodeNumber,
          ).notifier,
        )
        .updateDuration(duration);
    try {
      final dynamic platform = _player.platform;
      final dynamic rawChapters = await platform.getProperty('chapter-list');
      if (_isDisposing || !mounted) return;
      ref
          .read(
            episodeSkipControllerProvider(
              subjectId: args.subjectId,
              episodeNumber: args.episodeNumber,
            ).notifier,
          )
          .updateMpvChapters(rawChapters, duration: duration);
    } catch (_) {
      // Backend does not expose mpv properties (e.g. non-mpv platform).
    }
  }
```

In `_durationSubscription = _player.stream.duration.listen((duration) { ... })`:
call `unawaited(_refreshMpvSkipChapters(duration));`.

5. Add `_executeSkipAction(SkipAction action)` and wire `_onPositionChanged(Duration position)`:

```dart
  void _executeSkipAction(SkipAction action) {
    if (_isDisposing || !mounted) return;
    switch (action.type) {
      case SkipActionType.seekTo:
        final target = action.targetPosition;
        if (target == null) return;
        _skipPromptEngine.onUserSeek(target);
        if (_isCasting) {
          unawaited(_castChannel.seek(target.inMilliseconds));
        } else {
          unawaited(_player.seek(target));
        }
      case SkipActionType.nextEpisode:
        _playNextEpisode();
    }
  }
```

Inside `_onPositionChanged(Duration position)` (line 694):

```dart
  void _onPositionChanged(Duration position) {
    if (_isDisposing || !mounted) return;
    final duration = _player.state.duration;
    _checkAutoMarkForProgress(position.inMilliseconds, duration.inMilliseconds);
    _pushNowPlayingMetadata(force: false);

    final args = _skipProviderArgs;
    final plan = ref.read(
      episodeSkipControllerProvider(
        subjectId: args.subjectId,
        episodeNumber: args.episodeNumber,
      ),
    );
    final outcome = _skipPromptEngine.onPositionTick(
      position: position,
      duration: duration,
      plan: plan,
      autoSkipOp: _playbackPrefs?.autoSkipOp ?? false,
      autoSkipEd: _playbackPrefs?.autoSkipEd ?? false,
      autoPlayNext: _playbackPrefs?.autoPlayNext ?? true,
      hasNextEpisode: _activeIndex < _episodes.length - 1,
      isCasting: _isCasting,
      controlsVisible: _controlsVisible,
    );
    if (outcome.immediateCommand != null) {
      _executeSkipAction(outcome.immediateCommand!);
    }
    if (_activeSkipPrompt != outcome.prompt ||
        _undoSkipBanner != outcome.undoBanner) {
      setState(() {
        _activeSkipPrompt = outcome.prompt;
        _undoSkipBanner = outcome.undoBanner;
      });
    }
  }
```

6. Notify `_skipPromptEngine` on episode switches and manual seeks:
- In `_switchToEpisode` (around line 1044): reset `_skipPromptEngine.reset()`, `_activeSkipPrompt = null`, `_undoSkipBanner = null`.
- In `_seekBy` (line 1173), `_handleHorizontalDragEnd` (line 876), and `PlayerBottomBar.onSeek`: call `_skipPromptEngine.onUserSeek(target)` before seeking.

7. Upgrade `_skipIntro()` and keyboard shortcut `LogicalKeyboardKey.keyS`:
- In `LogicalKeyboardKey.keyS` handler (line 1136):
  ```dart
      case LogicalKeyboardKey.keyS:
        final prompt = _activeSkipPrompt;
        if (prompt != null) {
          _skipPromptEngine.dismiss(prompt.segment.id);
          setState(() => _activeSkipPrompt = null);
          _executeSkipAction(prompt.action);
        } else {
          unawaited(_skipIntro());
        }
        return KeyEventResult.handled;
  ```
- In `_skipIntro()` (line 951): check `plan.opening` first (`if (op != null && current < op.end) { _skipPromptEngine.onUserSeek(op.end); await _player.seek(op.end); return; }`), and use `Duration(seconds: plan.fallbackOpSpanSec)` instead of hardcoded `_skipIntroOffset` when falling back!

8. Watch `episodeSkipControllerProvider` in `build()` and wire `PlayerBottomBar` + `SkipSegmentOverlayPill`:
- In `build()`:
  ```dart
    final skipArgs = _skipProviderArgs;
    final skipPlan = ref.watch(
      episodeSkipControllerProvider(
        subjectId: skipArgs.subjectId,
        episodeNumber: skipArgs.episodeNumber,
      ),
    );
  ```
- Pass `skipSegments: skipPlan.segments` and dynamic `skipIntroLabel` (`skipPlan.opening != null && pos < skipPlan.opening!.end ? '跳过片头' : '跳过片头 +${skipPlan.fallbackOpSpanSec}s'`) to `PlayerBottomBar`.
- Mount `AnimatedPositioned` right above `PlayerBottomBar` in the `Stack` (when `!_isMiniPlayer`):
  ```dart
                    if (!_isMiniPlayer &&
                        (_undoSkipBanner != null ||
                            (_activeSkipPrompt != null &&
                                (_controlsVisible ||
                                    _activeSkipPrompt!.isVisible))))
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        right: 24,
                        bottom: _controlsVisible ? 96 : 28,
                        child: SkipSegmentOverlayPill(
                          prompt: _activeSkipPrompt == null
                              ? null
                              : ActiveSkipPrompt(
                                  segment: _activeSkipPrompt!.segment,
                                  action: _activeSkipPrompt!.action,
                                  isVisible:
                                      _controlsVisible ||
                                      _activeSkipPrompt!.isVisible,
                                ),
                          undoBanner: _undoSkipBanner,
                          onSkip: () {
                            final prompt = _activeSkipPrompt;
                            if (prompt == null) return;
                            _skipPromptEngine.dismiss(prompt.segment.id);
                            setState(() => _activeSkipPrompt = null);
                            _executeSkipAction(prompt.action);
                          },
                          onDismiss: () {
                            final prompt = _activeSkipPrompt;
                            if (prompt == null) return;
                            _skipPromptEngine.dismiss(prompt.segment.id);
                            setState(() => _activeSkipPrompt = null);
                          },
                          onUndo: () {
                            final cmd = _skipPromptEngine.undo();
                            setState(() => _undoSkipBanner = null);
                            if (cmd != null) {
                              _executeSkipAction(cmd);
                            }
                          },
                        ),
                      ),
  ```

- [ ] **Step 4: Run formatting, version sync check, static analysis, and the full test suite**

Run:
```bash
dart format lib test
./scripts/check_version_sync.sh
flutter analyze
flutter test
```
Expected: `dart format` clean, version sync OK, `flutter analyze` `No issues found!`, and all `1,454+` tests in `flutter test` passing with 0 warnings.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/ui/player/player_screen.dart test/ui/player/player_screen_test.dart && rtk git commit -m "feat(player): integrate automatic OP/ED detection, timeline highlights, and smart skip"
```
