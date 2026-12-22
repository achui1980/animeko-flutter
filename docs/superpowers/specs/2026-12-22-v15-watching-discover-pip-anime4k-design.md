# AniMeow v1.5 — Watching Progress, Season/Rankings Discovery, macOS Mini-Player/NowPlaying & Subtitle/Anime4K Design

**Date**: 2026-12-22
**Scope**: Four orthogonal user-selected capabilities (excluding local backup / WebDAV / completion-rating prompt per user instruction):
1. **Watching Collection Progress + Unwatched Badge + 1-Tap Resume (`在看` Tab)**
2. **Seasonal Anime Guide + Bangumi Top Rankings (`季度新番导览 & Bangumi 排行榜`)**
3. **macOS Global Floating Mini-Player (PiP) + System Media Keys / Now Playing (`全局置顶迷你窗 + 系统媒体中心`)**
4. **Subtitle Style Customization + Real-Time Anime4K Upscaling (`字幕样式调节 + Anime4K 超分`)**

---

## 1. Watching Collection Progress, Unwatched Badge & 1-Tap Resume

### Data & Domain
- `MyCollectionSubject` (`lib/data/subject/subject_models.dart`):
  - Optionally parse embedded `episodes: List<SubjectEpisode>?` when present in `GET /v2/subjects/list`.
- `WatchingCollectionProgressController` (`lib/domain/subject/watching_collection_progress_controller.dart`):
  - Pure-Dart `WatchingProgressSummary`:
    - `subjectId`, `watchedCount`, `airedCount`, `totalCount`, `unwatchedAiredCount` (`max(0, airedCount - watchedCount)`), `nextEpisode: SubjectEpisode?`, `isResumingInProgress: bool`.
  - Uses embedded `episodes` when present or falls back to `SubjectApi.getSubject(subjectId)` with max concurrency 3, combined with `SubjectEpisodeProgressController(subjectId)` and `LastPlayedEpisodeStorage`.

### UI (`lib/ui/collection/my_collection_screen.dart` & `lib/ui/collection/watching_progress_widgets.dart`)
- Active on `_CollectionTab.doing` (`在看`):
  - **List view**: Displays progress caption (`已看 X / 更新至 Y 话（全 Z 话）`), thin `LinearProgressIndicator`, accent badge (`有 N 集未看` when `unwatchedAiredCount > 0`), and 1-tap `▶ 续看第 K 话` / `▶ 看第 1 话` button.
  - **Grid view**: Top-right `未看 N` pill badge + bottom `▶ 第 K 话` action chip.
  - **1-Tap Resume Flow**: Queries `subjectEpisodesControllerProvider` + `subjectMainEpisodesControllerProvider`; when a matched `MergedEpisode` exists for `nextEpisode`, navigates directly to `/subject/$subjectId/play?name=...` with `MergedEpisode` in `extra`; otherwise opens `EpisodePlaybackSheet` or navigates to `/subject/$subjectId`.

---

## 2. Seasonal Anime Guide & Bangumi Top Rankings

### Verified Backend APIs (`https://api.animeko.org`, zero auth required)
- `GET /v1/schedule/seasons` -> list of `{year, season, id}` (`2026q4`, `2026q2`, ...).
- `GET /v1/schedule/season/{seasonId}` -> `{seasonId, list: [{bangumiId, name, begin, recurrence, mikanId}]}` for weekday broadcast badges.
- `GET /v2/subjects/search` extended with optional `airDates`, `ranks`, `ratings` CSV parameters:
  - Seasonal stream: `q=&airDates=>=YYYY-MM-DD,<YYYY-MM-DD&sortBy=collectionDesc|ratingDesc|airDateDesc`
  - Bangumi Rankings: `q=&ranks=>=1&sortBy=rankAsc` (plus high-score `ratings=>=7.5&sortBy=ratingDesc` and popularity `sortBy=collectionDesc`), combinable with `airDates` (year filter) and `tags` (category filter).

### Navigation & UI
- **`ScheduleScreen` (`/schedule?tab=season`)**: Top `SegmentedButton` switching `周播时间表 | 季度新番` (`SeasonGuideView`: year/quarter selector, sort selector, weekday badge, refresh & infinite scroll).
- **`RankingsScreen` (`/rankings`)**: Top-3 gold/silver/bronze rank medals (`#1`, `#2`, `#3`), mode switcher (`全站总榜 / 高分严选 / 人气追番`), year filter, category tag chips (`全部 / TV / 剧场版 / OVA / 科幻 / 奇幻 / 恋爱 / 搞笑 / 日常 / 悬疑`), list/grid toggle, refresh & infinite scroll.
- **Discovery Entry Points**:
  - `HomeScreen` AppBar `Bangumi 排行榜` icon button (`Icons.emoji_events_outlined`).
  - `SearchScreen` idle state quick discovery cards (`🏆 Bangumi 排行榜` -> `/rankings`, `🌸 季度新番导览` -> `/schedule?tab=season`).

---

## 3. macOS Global Floating Mini-Player (PiP) & Now Playing Media Center

### Native macOS Bridges (`macos/Runner/`)
- **`DesktopWindowBridge.swift` (`animeko/desktop_window`)**:
  - `enterMiniPlayer`: Saves normal `window.frame`, lowers `minSize`/`contentMinSize` to `320×180`, sets `level = .floating`, `collectionBehavior` `.canJoinAllSpaces` & `.fullScreenAuxiliary`, locks `contentAspectRatio = NSSize(width: 16, height: 9)`, hides titlebar chrome, enables `isMovableByWindowBackground`, and animates window to bottom-right `480×270`.
  - `exitMiniPlayer`: Restores `level = .normal`, clears aspect ratio lock, restores `900×620` `minSize`, and restores saved `window.frame`.
  - `startDrag`: Performs native window drag from Flutter gesture event.
- **`NowPlayingBridge.swift` (`animeko/now_playing` + `animeko/now_playing_events`)**:
  - Updates `MPNowPlayingInfoCenter.default()` (`title`, `artist`/subject name, `duration`, `elapsedPlaybackTime`, `playbackRate`, async `MPMediaItemArtwork`, `playbackState`).
  - Registers `MPRemoteCommandCenter.shared()` (`play`, `pause`, `togglePlayPause`, `nextTrack`, `previousTrack`, `changePlaybackPosition`, `skipForward`, `skipBackward`) and streams commands to Dart.

### Dart & Player Integration
- `DesktopWindowChannel`, `NowPlayingChannel`, and `MiniPlayerOverlay` (`lib/ui/player/mini_player_overlay.dart`).
- `PlayerBottomBar` adds `Key('mini-player-button')` (`置顶小窗 (P)`); `PlayerScreen` binds `P` shortcut, auto-restores normal window on fullscreen/back/dispose, renders `MiniPlayerOverlay` when in mini-player mode, and syncs Now Playing metadata & remote commands.

---

## 4. Subtitle Style Customization & Anime4K Upscaling

### Bundled Shaders & Preferences
- Official MIT-licensed `bloc97/Anime4K` v4 GLSL shaders bundled under `assets/shaders/anime4k/*.glsl` and extracted on demand to `<ApplicationSupportDirectory>/shaders/anime4k/`.
- `Anime4kPreset` (`off`, `lite`, `balanced`, `hq`) and `SubtitleStylePreferences` (`scale` `0.7..1.6`, `position` `70..105`, `borderSize` `0.0..5.0`, `backgroundOpacity` `0.0..0.8`, `overrideAss` `bool`) persisted in `PlaybackPreferencesStorage`.
- `Anime4kShaderManager` applies `glsl-shaders` (`;` on Windows, `:` on POSIX) and subtitle properties (`sub-scale`, `sub-pos`, `sub-border-size`, `sub-back-color`, `sub-ass-override`) live on `media_kit` `Player` without restarting video.

### UI
- `TrackSwitchSheet`: Adds **「字幕样式」** controls (font scale, vertical position, border size, dark box toggle, ASS override toggle, reset button) with instant live preview.
- `PlaybackPreferencesSheet`: Adds global default **「Anime4K 超分画质」** selector.
- `PlayerBottomBar` `•••` More menu + `PlayerScreen`: Adds `Key('more-action-anime4k')` for live in-player Anime4K preset switching.

---

## 5. File-Disjoint Orca Orchestration Waves

- **Wave 1 (4 parallel isolated worktrees, zero overlapping files)**:
  - `v15-w1-watching-progress`: `subject_models.dart`, `watching_collection_progress_controller.dart`, `watching_progress_widgets.dart`, `my_collection_screen.dart` + tests.
  - `v15-w2-season-rankings`: `season_models.dart`, `schedule_api.dart`, `search_api.dart`, `season_guide_controller.dart`, `rankings_controller.dart`, `season_guide_view.dart`, `schedule_screen.dart`, `rankings_screen.dart`, `router.dart`, `home_screen.dart`, `search_screen.dart` + tests.
  - `v15-w3-macos-pip-nowplaying`: `DesktopWindowBridge.swift`, `NowPlayingBridge.swift`, `MainFlutterWindow.swift`, `project.pbxproj`, `desktop_window_channel.dart`, `now_playing_channel.dart`, `mini_player_overlay.dart` + tests & debug macOS build check.
  - `v15-w4-subtitle-style-anime4k`: `pubspec.yaml`, `playback_preferences_storage.dart`, `anime4k_shader_manager.dart`, `track_switch_sheet.dart`, `playback_preferences_sheet.dart` + tests.
- **Wave 2 (1 integration worker branched from merged Wave 1)**:
  - `v15-w5-player-pip-anime4k-wiring`: `player_bottom_bar.dart`, `player_screen.dart`, `fake_platform_player.dart` + tests.
