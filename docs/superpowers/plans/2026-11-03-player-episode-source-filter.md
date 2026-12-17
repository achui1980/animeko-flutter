# Player Episode Source Filter Implementation Plan

> **For agentic workers:** Use executing-plans to implement this single UI task.

**Goal:** Default the player episode drawer to the currently playing source.

**Architecture:** Give the shared grid an optional initial source filter. The
player passes its current source when mounting the drawer; subject detail omits
the filter. Retain the grid's local chip browsing state until it unmounts.

**Tech Stack:** Dart, Flutter, existing widget tests.

**Spec:** `docs/superpowers/specs/2026-11-03-player-episode-source-filter-design.md`

## Global Constraints

- Preserve “全部” and all source chips.
- Missing initial source falls back to all episodes.
- Subject detail continues to default to all episodes.
- No changes to playback resolution or persistent settings.

## Task 1: Initial filter and player integration

**Files:**
- Modify `lib/ui/subject/episode_source_grid.dart`: optional input and initialization.
- Modify `lib/ui/player/player_screen.dart`: supply current source; update comment.
- Test `test/ui/subject/episode_source_grid_test.dart`: initial filtering and fallback.

**Interfaces:**
- Consumes existing `MergedEpisode.sourceId` and drawer mount/unmount lifecycle.
- Produces optional `String? initialSourceId` on `EpisodeSourceGrid`.

- [x] Add widget tests with `initialSourceId: 'xifan'` asserting only its episode
  is shown, its chip is selected, and selecting “全部” restores both episodes.
  Add a missing-source case asserting both episodes and the “全部” chip selected.
- [x] Run `rtk flutter test test/ui/subject/episode_source_grid_test.dart`.
  Expected: missing parameter compilation failure before implementation.
- [x] Add `this.initialSourceId` and `final String? initialSourceId`, then initialize
  selection in `initState`:

  ```dart
  super.initState();
  final initialSourceId = widget.initialSourceId;
  if (widget.episodes.any((episode) => episode.sourceId == initialSourceId)) {
    _selectedSourceId = initialSourceId;
  }
  ```

- [x] Pass `initialSourceId: _currentEpisode.sourceId` in `_buildDrawer`; describe
  reset to the playing source in its documentation.
- [x] Exercise disposal/reopening with a different initial source and check its
  selected chip. Retain existing manual filtering and default-all tests.
- [x] Run targeted widget tests, format touched Dart files, run
  `rtk flutter analyze` and `rtk flutter test`. Expected: no analysis errors and
  all tests passing. Review only task-owned diffs. No commit requested.

## Execution record

- Single task, no shared interfaces between tasks.
- Work stays in the user's active workspace to deliver the requested small edit.
  Existing Xifan changes belong to separate work.
- RED: new widget tests failed to compile before `initialSourceId` existed.
- GREEN: all 9 grid widget tests passed after implementation.
- Formatted the three touched Dart files; `rtk git diff --check` passed.
- `rtk flutter analyze`: 37 existing info diagnostics, no warnings or errors.
- First full test run encountered a late asynchronous database-close error in
  the download queue retry test. Its file passed independently (7 tests), and
  a second full `rtk flutter test` passed all 1074 tests without code changes.
- Reviewed task-owned diffs against the approved behavior: current-source
  initialization, manual chip browsing, remount reset and missing-source fallback.
