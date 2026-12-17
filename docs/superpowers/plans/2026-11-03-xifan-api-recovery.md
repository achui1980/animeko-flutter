# Xifan API Recovery Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restore the existing Next search and playback pipeline using the live site's current public configuration.

**Architecture:** Keep the existing XifanApi dispatch, parsers and candidate ordering. Replace the retired Supabase hostname and publishable key with the site's current API configuration.

**Tech Stack:** Dart, Flutter, Dio, Riverpod.

**Spec:** `docs/superpowers/specs/2026-11-03-xifan-playback-recovery-design.md`

## Global Constraints

- No new dependencies or global proxy changes.
- Preserve Next-first search, legacy fallback and candidate order.
- Do not commit unless explicitly requested.

## Task 1: Update public API configuration

**Files:**
- Modify: `lib/data/xifan/xifan_api.dart` — API endpoints, key and related comments.
- Modify: `test/data/xifan/xifan_api_test.dart` — tighten existing configuration checks.

**Interfaces:** Existing `search`, `listEpisodes`, `resolvePlaybackUrl` and generated provider signatures remain unchanged.

- [ ] Update existing search and playback mock expectations to `https://api.xifanacg.com/rest/v1/rpc/search_animes` and `https://api.xifanacg.com/functions/v1/issue-web-playback`; expect the current public key in the existing provider test.
- [ ] Run `rtk proxy flutter test test/data/xifan/xifan_api_test.dart`; expect failures with the retired configuration.
- [ ] Replace endpoint strings and set `_xifanSupabaseApiKey` to `sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA`. Update API comments to reflect the 2026-11-03 investigation.
- [ ] Run the targeted tests again; expect all passing.
- [ ] Run `rtk proxy flutter analyze` and `rtk proxy flutter test`; expect no new analysis errors and a passing suite.
- [ ] Verify the actual configured client against FX search, RSC episodes and playback candidates when network access permits; report network or UI verification limits precisely.
- [ ] Review `rtk git diff --check` and the final diff.

## Execution Results

- Updated existing regression checks first: retired configuration failed three checks; updated configuration passed all 27 Xifan tests.
- Updated API hostname, publishable key and playback URL; reviewed the final source diff. `dart format --output=none --set-exit-if-changed` and `git diff --check` passed.
- A temporary live probe using the real providers and XifanApi with direct networking searched FX (ID 3433), parsed at least five episodes, and resolved three candidates each for episodes 1 and 5. Both primary URLs returned HTTP 206 with an MP4 `ftyp` signature. Removed the network-dependent probe after verification. App UI playback was not exercised.
- `flutter analyze` reported 37 info-level findings, no errors or warnings.
- Two full-suite runs failed in `download_queue_controller_test.dart` (`retry re-resolves a preferred source and enqueues with it`): asynchronous download work accesses an already-closed Drift database after the test completes. The download test file passed all seven tests in isolation; the second full run reported 1071 passing and one failing. Full-suite verification remains blocked by this separate download test failure.
