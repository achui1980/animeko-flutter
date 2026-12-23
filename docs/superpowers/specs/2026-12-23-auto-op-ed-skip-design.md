# AniMeow v1.6 (Sub-project 1) — Automatic OP/ED Detection & Smart Skipping Design

**Date**: 2026-12-23
**Status**: Approved in brainstorming, pending user spec review
**Scope**: Cross-platform (macOS, Windows, Android, iOS) automatic OP/ED interval detection, timeline visualization, floating skip/undo pill, C-Part post-credits preservation, and playback preferences.
**Out of Scope**: Danmaku / bullet comments (explicitly deferred), client-side FFmpeg audio/black-frame decoding, Windows/Android native PiP & SMTC/MediaSession (covered by v1.6 Sub-projects 2 and 3).

---

## 1. Goals & User Experience Summary

1. **Three-tier OP/ED interval resolution** (`SkipSegmentResolver`):
   - **L1 — Embedded `libmpv` chapters (`chapter-list`)**: Zero-latency, frame-accurate extraction of OP, ED, Recap, and Preview/Sponsor chapters while preserving cold-open (`Avant`) story scenes.
   - **L2 — Cloud timestamp database (`AniList GraphQL` + `Aniskip v2`) with local SQLite caching**: Covers online MP4/HLS streams that lack embedded chapters, cached in Drift so offline downloaded episodes also benefit without network access.
   - **L3 — Per-subject OP duration memory & `+85s` manual fallback**: Retains the manual skip-intro button in `PlayerBottomBar` when neither L1 nor L2 yields intervals, using any remembered per-subject OP span (defaulting to `85s`).
2. **Non-intrusive default UX + optional full automation**:
   - **Default (`autoSkipOp = false`, `autoSkipEd = false`)**: Entering an OP or ED interval displays a floating translucent skip pill at the bottom-right of the video canvas (even when the transport bar auto-hides) and highlights OP/ED ranges on the seek bar track.
   - **Full-auto (`autoSkipOp = true` / `autoSkipEd = true`)**: Naturally crossing into `[segment.start, segment.start + 4s]` automatically seeks (or advances to the next episode) and shows a 5-second **"已自动跳过片头/片尾 · 撤销"** pill. Clicking **撤销** restores the pre-skip position and marks that segment dismissed for the current playback session so re-watching never loops.
3. **Smart C-Part (post-credits scene) preservation**:
   - Skipping ED seeks to `ed.end` whenever post-ED story content exists (an explicit post-ED story chapter > 15s, or `duration - ed.end > 20s` when chapters are absent).
   - When `duration - ed.end <= 20s` (or only a `Preview/Sponsor` chapter follows) and a next episode is available, skipping ED jumps directly to the next episode.

---

## 2. Layered Architecture & File Layout

All new domain files under `lib/domain/play/` remain **100% pure Dart** (zero `package:flutter` imports) per `AGENTS.md`.

```
lib/
  data/
    local_database.dart                        # Schema v6: MalSubjectMappings + EpisodeSkipCache tables
    play/
      anilist_mal_mapper.dart                  # AniList GraphQL search + Bangumi SubjectDetail disambiguator
      aniskip_api.dart                         # Aniskip v2 REST client + DTO parsing
      skip_cache_repository.dart               # Drift read/write + TTL policies for MAL mapping & skip times
    settings/
      playback_preferences_storage.dart        # autoSkipOp, autoSkipEd, subjectOpSpanSec(subjectId)
  domain/
    play/
      skip_segment.dart                        # Pure value types: SkipSegment, EpisodeSkipPlan, SkipAction
      mpv_chapter_parser.dart                  # Parses raw mpv chapter-list JSON/List into typed chapters
      skip_segment_resolver.dart               # Merges L1 chapters + L2 Aniskip + ±12s drift guard
      skip_prompt_engine.dart                  # Pure state machine: active prompt, auto-skip trigger, undo, seek guard
      episode_skip_controller.dart             # @riverpod controller orchestrating L1 + L2 for (subjectId, episodeSort)
  ui/
    player/
      skip_segment_slider_track.dart           # Custom SliderTrackShape painting OP/ED highlight bands
      skip_segment_overlay_pill.dart           # Floating skip prompt pill + 5s auto-skip undo toast pill
      player_bottom_bar.dart                   # Integrates SkipSegmentSliderTrackShape & dynamic manual button label
      player_screen.dart                       # Wires mpv chapters, position ticks, keyboard 'S', seek/next actions
    settings/
      playback_preferences_sheet.dart          # Adds SwitchListTile toggles for autoSkipOp and autoSkipEd
```

Mirror unit and widget tests live 1:1 under `test/data/play/`, `test/domain/play/`, `test/ui/player/`, and `test/ui/settings/`.

---

## 3. Data Layer & Persistence (`schemaVersion: 6`)

### 3.1 Drift Tables (`lib/data/local_database.dart`)

1. **`MalSubjectMappings`** (mirrors `MikanSubjectMappings`, no FK to legacy `Subjects`):
   - `subjectId` (`IntColumn`, PK — Bangumi subject ID)
   - `malId` (`IntColumn`, nullable — `null` records a confirmed negative lookup)
   - `resolvedAt` (`DateTimeColumn`)
   - **TTL policy**: Positive `malId != null` never expires; negative `malId == null` expires after **7 days** (`negativeTtl = Duration(days: 7)`), allowing newly-airing anime to resolve once indexed.

2. **`EpisodeSkipCache`**:
   - `malId` (`IntColumn`)
   - `episodeNumber` (`TextColumn` — normalized episode number string, e.g. `'1'`, `'12'`, `'12.5'`)
   - `payloadJson` (`TextColumn` — serialized list of Aniskip results; `'[]'` for 404/empty)
   - `fetchedAt` (`DateTimeColumn`)
   - Primary key: `{malId, episodeNumber}`
   - **TTL policy**: Non-empty intervals stay valid for **30 days**; empty `'[]'` results expire after **3 days** so newly crowdsourced timestamps are picked up quickly.

3. **Migration (`from < 6`)**:
   - `await m.createTable(malSubjectMappings);`
   - `await m.createTable(episodeSkipCache);`

### 3.2 `AniListMalMapper` (`lib/data/play/anilist_mal_mapper.dart`)

Queries `POST https://graphql.anilist.co` using a dedicated `Dio` instance (5s connect/receive timeout; inherits `ProxyHttpOverrides` automatically so user proxy settings apply):

```graphql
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
```

**Disambiguation scoring against Bangumi `SubjectDetail`** (prevents Season 1 / Season 2 / OVA mixups):
- **Candidate query order**: `subject.name` (original Japanese title) first; if zero valid candidates, retry once with `subject.nameCn` or first Japanese/Romaji entry in `subject.aliases`.
- **Hard rejection filters**:
  - `idMal == null` -> reject.
  - If both `subject.airDate` (`YYYY-MM-DD`) and AniList `startDate.year` exist, reject candidates whose start date differs by **> 60 days** (when full date known) or **> 1 calendar year** (when only year known).
  - Format mismatch: if `subject.platform == '剧场版'` and AniList `format != 'MOVIE'` (or vice versa), reject.
- **Scoring (`0..100`)**:
  - Exact normalized title match (`native`, `romaji`, `english`, or `synonyms` against `subject.name` / `subject.aliases`): `+50` (normalized substring/token overlap >= 0.8: `+30`).
  - Start date within `±7 days`: `+35` (`±45 days`: `+25`, same year+month: `+20`).
  - Format match (`TV`↔`TV`/`TV_SHORT`, `OVA`↔`OVA`/`SPECIAL`, `Web`↔`ONA`, `剧场版`↔`MOVIE`): `+10`.
  - Episode count exact match (when both > 0): `+5`.
- **Acceptance threshold**: Top candidate must score **>= 65**; otherwise store `malId = null` (negative cache, 7-day TTL) rather than risking wrong-season skip times.

### 3.3 `AniskipApi` (`lib/data/play/aniskip_api.dart`)

- Endpoint: `GET https://api.aniskip.com/v2/skip-times/{malId}/{episodeNumber}`
  - Query params: `types[]=op&types[]=mixed-op&types[]=ed&types[]=mixed-ed&types[]=recap&episodeLength=0` (`episodeLength=0` asks Aniskip to return all community-submitted intervals along with each entry's `episodeLength` metadata so our client can perform explicit drift checking against actual `mpv` duration).
- HTTP `404` or `found: false` is treated as a normal empty list `[]` (cached for 3 days, never thrown as an error).
- Maps `skipType`:
  - `'op'` | `'mixed-op'` -> `SkipSegmentKind.opening`
  - `'ed'` | `'mixed-ed'` -> `SkipSegmentKind.ending`
  - `'recap'` -> `SkipSegmentKind.recap`

### 3.4 `PlaybackPreferencesStorage` Additions

- `playback_pref_auto_skip_op` (`bool`, default `false`)
- `playback_pref_auto_skip_ed` (`bool`, default `false`)
- `playback_pref_op_span_<subjectId>` (`int` seconds, clamped `30..180`, default `85`): updated only when an explicit OP segment (`mpvChapter` or high-confidence `aniskip`) is observed for that subject, providing a smarter fallback duration for later unindexed episodes of the same show.

---

## 4. Domain Logic & State Machine

### 4.1 `MpvChapterParser` & `SkipSegmentResolver`

1. **Chapter classification (`MpvChapterParser`)**:
   - Reads `chapter-list` into sorted chapters `[start, end]` where `end` is the next chapter's `time` (or video `duration` for the final chapter). Chapters shorter than `5s` or with `end <= start` are ignored.
   - **OP pattern**: `(?:^|\b)(op|opening|intro)(?:\b|\d|$)|片头|片頭|オープニング` (case-insensitive). **Deliberately excludes `avant` / `cold open` / `アバン`** so pre-title story scenes are never skipped.
   - **ED pattern**: `(?:^|\b)(ed|ending|outro|credits)(?:\b|\d|$)|片尾|エンディング`.
   - **Preview / Sponsor pattern**: `(?:^|\b)(preview|next\s*episode|pv|sponsor)(?:\b|$)|预告|預告|次回|提供`.
   - **Recap pattern**: `(?:^|\b)(recap|previously)(?:\b|$)|前情|回顾|回顧|あらすじ`.
   - Any other chapter (e.g., `Part A`, `Part B`, `Part C`, `C-Part`, `Epilogue`, `本篇`, or untitled story chapter >= 15s) is classified as **story content**.

2. **Three-tier merge & drift guard (`SkipSegmentResolver.resolve`)**:
   - If L1 chapters provide an `opening` segment, keep L1's `opening`; otherwise take L2 Aniskip's `opening` (if present).
   - Same per-kind merge for `ending` and `recap`: L1 wins per kind, L2 fills missing kinds.
   - **Duration drift guard (`canAutoSkip` flag on each `SkipSegment`)**:
     - L1 `mpvChapter` segments always have `canAutoSkip = true`.
     - L2 `aniskip` segments compare actual player `duration` (once `duration > Duration.zero`) against the Aniskip entry's `episodeLength`:
       - If `episodeLength > 0` and `|(duration.inSeconds - episodeLength)| <= 12` (and `segment.end <= duration`), `canAutoSkip = true`.
       - If drift exceeds `±12s` (e.g., broadcast sponsor bumper vs. web rip) or player `duration` is unknown, `canAutoSkip = false` (still shown on timeline & manual floating pill if `segment.end < duration`, never auto-skipped).
       - Any segment whose `start >= duration` is discarded; `end` is clamped to `duration`.

3. **Smart C-Part ending target (`EpisodeSkipPlan.resolveEndingAction`)**:
   - Given `ending` segment, `duration`, `chapters`, and `hasNextEpisode`:
     - **Case 1 (Embedded chapters present)**: If at least one **story content** chapter starts at or after `ending.end - 1s` with length `>= 15s`, return `SkipAction.seekTo(ending.end, label: '跳过片尾')` to preserve C-Part. Otherwise, if remaining after `ending.end` contains only Preview/Sponsor or is `<= 20s`, return `hasNextEpisode ? SkipAction.nextEpisode(label: '跳过片尾 · 下一集') : SkipAction.seekTo(ending.end, label: '跳过片尾')`.
     - **Case 2 (Aniskip only, no chapters)**: If `duration - ending.end > const Duration(seconds: 20)`, return `SkipAction.seekTo(ending.end, label: '跳过片尾')` (conservatively protects post-credits scenes). Otherwise return `hasNextEpisode ? SkipAction.nextEpisode(label: '跳过片尾 · 下一集') : SkipAction.seekTo(ending.end, label: '跳过片尾')`.

### 4.2 `SkipPromptEngine` (Pure Dart State Machine)

Tracks playback ticks without timers or Flutter dependencies (`now` timestamp injected for deterministic tests):

- **Active window**: `position >= segment.start && position < segment.end - const Duration(seconds: 3)` (restricts to `opening` and `ending` segments).
- **Manual seek suppression**:
  - Engine records `lastPosition`. If `position` jumps forward/backward into `(segment.start + 4s, segment.end)` in a single step (`|position - lastPosition| > 4s`) or the caller notifies `onUserSeek(target)`, that entry is marked `manualEntry = true`: the manual skip pill still appears so the user can skip if desired, **but `autoSkip` will not fire**.
- **Auto-skip execution conditions** (all must hold):
  1. `autoSkipOp` (for OP) or `autoSkipEd` (for ED) is `true`.
  2. `segment.canAutoSkip == true`.
  3. `!isCasting` (AirPlay / LAN Cast active -> manual pill only).
  4. Segment ID not in `dismissedSegmentIds` and not in `autoSkippedSegmentIds`.
  5. Natural playback entry into `[segment.start, segment.start + 4s]` (`!manualEntry`).
- **Undo lifecycle**:
  - When auto-skip triggers, engine emits an immediate `SkipCommand` (`SeekTo` or `PlayNextEpisode` — note: if `SkipAction` is `PlayNextEpisode`, auto-skip only auto-advances when `autoPlayNext` is also `true`; otherwise it seeks to `ending.end`), records `UndoState(originPosition, segment, expiresAt: now + 5s)`, and adds `segment.id` to `autoSkippedSegmentIds`.
  - Calling `undo()` returns `SeekTo(originPosition)`, clears `UndoState`, and adds `segment.id` to `dismissedSegmentIds` so playback from `originPosition` plays through the OP/ED uninterrupted.
- **Manual pill visibility**:
  - When `autoSkip` does not fire and segment is not in `dismissedSegmentIds`:
    - Pill becomes visible automatically for **8 seconds** after entering the segment (`now < enteredAt + 8s`), **or** whenever player transport controls are visible (`controlsVisible == true`).
    - Clicking `×` adds `segment.id` to `dismissedSegmentIds` for the rest of the episode.

---

## 5. UI Components & Player Integration

### 5.1 Seek Bar Highlight Bands (`lib/ui/player/skip_segment_slider_track.dart`)

- `SkipSegmentSliderTrackShape extends RoundedRectSliderTrackShape`:
  - Calls `super.paint(...)` first so standard active/inactive track rendering is unchanged.
  - When `duration > Duration.zero` and `segments` is non-empty, paints rounded highlight capsules directly over the track rect at `[start / duration, end / duration]`:
    - `opening`: Amber accent (`Color(0xFFFFB300)` at 75% alpha).
    - `ending`: Cyan/Teal accent (`Color(0xFF26C6DA)` at 75% alpha).

### 5.2 Floating Skip & Undo Pill (`lib/ui/player/skip_segment_overlay_pill.dart`)

- Positioned at `right: 24, bottom: controlsVisible ? 96 : 28` inside `PlayerScreen`'s video `Stack` (animated via `AnimatedPositioned` so it smoothly lifts above `PlayerBottomBar` when controls appear, and hidden completely when `_isMiniPlayer == true`).
- Two visual states:
  1. **Active Skip Prompt** (`Key('skip-segment-pill')`):
     - Primary action button (`跳过片头` / `跳过片尾` / `跳过片尾 · 下一集`, `Icons.fast_forward_rounded`) + compact dismiss icon button (`Key('skip-segment-dismiss')`, `Icons.close`, 16px).
  2. **Auto-Skip Undo Toast** (`Key('skip-undo-pill')`):
     - Displays `已自动跳过片头` / `已自动跳过片尾` + `TextButton` `撤销` (`Key('skip-undo-button')`).

### 5.3 Manual Fallback & Shortcut `S` (`PlayerScreen` & `PlayerBottomBar`)

- Keyboard shortcut `S`:
  - If an active `SkipSegment` (`opening` or `ending`) is currently active, executes that segment's `SkipAction` (exact OP/ED end or next episode).
  - Otherwise falls back to existing manual `_skipIntro()` (`chapter-list` check -> remembered per-subject OP span / `+85s`).
- `PlayerBottomBar` `Key('skip-intro-button')`:
  - Label updates dynamically: when an OP segment is known and `position < op.end`, tapping jumps to `op.end` (`跳过片头`); otherwise jumps `+${fallbackSeconds}s` (`跳过片头 +85s`).

### 5.4 Settings UI (`lib/ui/settings/playback_preferences_sheet.dart`)

Under `播放与片源偏好` right below `自动连播下一集`:
- `SwitchListTile` (`Key('settings-auto-skip-op')`):
  - Title: `自动跳过片头 (OP)`
  - Subtitle: `识别到片头区间时自动跳过（关闭时显示浮动跳过按钮）`
- `SwitchListTile` (`Key('settings-auto-skip-ed')`):
  - Title: `自动跳过片尾 (ED)`
  - Subtitle: `自动跳过片尾并智能保留片尾彩蛋（C-Part）`

---

## 6. Error Handling & Edge Cases

- **Network failures / rate limits / offline playback**: `EpisodeSkipController` catches all `DioException` / parse errors silently and returns L1-only `EpisodeSkipPlan`. Video startup and playback never await AniList or Aniskip calls.
- **Episode number normalization**: Specials/OVAs with non-numeric sort strings are parsed cleanly (`12.0` -> `'12'`, `12.5` -> `'12.5'`); if episode sort <= 0 or unparseable, Aniskip lookup is skipped while L1 chapters still work.
- **Episode switching in-place**: When `PlayerScreen` switches to another episode, `SkipPromptEngine.reset()` clears session state, L1 chapters re-parse on the new stream's `duration` event, and `EpisodeSkipController` resolves the new episode's plan.
- **Casting (`_isAnyCastActive`)**: Auto-skip is suppressed; manual pill click routes seek through `_activeCastSeek` (or `_switchToEpisode` when advancing to next episode).

---

## 7. Verification & Test Plan

1. **Unit tests (`test/data/play/` & `test/domain/play/`)**:
   - `mpv_chapter_parser_test.dart`: OP/ED/Recap/Preview regexes; verifies `Avant` / `アバン` is preserved as story content rather than skipped as OP; ignores malformed/zero-length chapters.
   - `anilist_mal_mapper_test.dart`: Multi-season disambiguation by `airDate` + `format` + native/romaji/alias titles; rejects low-confidence matches (< 65); caches positive permanently and negative for 7 days in in-memory Drift DB.
   - `aniskip_api_test.dart` & `skip_cache_repository_test.dart`: Parses `op`, `mixed-op`, `ed`, `mixed-ed`, `recap`; handles 404 as empty cached list (3-day TTL vs 30-day positive TTL).
   - `skip_segment_resolver_test.dart`: L1 overrides L2 per kind; L1 OP + L2 ED complementary merge; `±12s` duration drift sets `canAutoSkip = false`; C-Part post-credits preservation (`story chapter > 15s` and `duration - ed.end > 20s` vs `<= 20s` next-episode jump).
   - `skip_prompt_engine_test.dart`: Manual prompt 8s auto-hide + `controlsVisible` override; natural entry auto-skip + 5s undo + no re-skip after undo; user drag into middle of OP suppresses auto-skip; casting suppresses auto-skip.
2. **Widget tests (`test/ui/player/` & `test/ui/settings/`)**:
   - `skip_segment_overlay_pill_test.dart`: Renders prompt & undo modes, fires callbacks on skip / dismiss / undo.
   - `player_bottom_bar_test.dart`: Renders `SkipSegmentSliderTrackShape` without layout regressions across zero/non-zero duration and paints OP/ED segments.
   - `playback_preferences_sheet_test.dart`: Toggles `autoSkipOp` and `autoSkipEd` and persists to `SharedPreferences`.
3. **Repository gates**:
   - `dart run build_runner build --delete-conflicting-outputs`
   - `dart format lib test`
   - `flutter analyze` (zero issues)
   - `flutter test` (all existing + new tests green)
