# AGENTS.md

Flutter port of **Animeko** (formerly Ani, packaged as **AniMeow**), a Bangumi-backed
anime tracking/streaming app. The original is Kotlin Multiplatform + Compose
Multiplatform; this repo is a from-scratch Flutter rewrite supporting **macOS,
Windows, Android, and iOS** (release builds ship macOS DMG, Windows zip, and
split-ABI Android APKs). The KMP app is not in this repo — don't go looking for it here.

Design/planning docs for *why* things are built this way live in
`docs/superpowers/specs/` and `docs/superpowers/plans/` (dated markdown files).
Read `docs/superpowers/specs/2026-08-27-flutter-migration-phase1-design.md` first
for the full architecture rationale if a task touches app-wide structure.

## Flutter SDK version

**Recommended: Flutter 3.41.6 stable** (Dart `3.11.4`) — the version this repo's macOS
build has been verified end-to-end against. If multiple Flutter SDKs exist on the
machine (e.g. via fvm, or a leftover manual install), make sure `which flutter`
resolves to the same SDK in **both interactive and non-interactive shells** —
Xcode's Run Script build phases spawn non-interactive shells, so a PATH set only in
`~/.zshrc` (interactive) while `~/.zshenv` (all shells) points elsewhere will run two
different SDKs against the same `macos/Flutter/ephemeral` in one build, producing
errors like `target 'wakelock_plus' referenced in product 'wakelock-plus' is empty`.
`pubspec.yaml` pins plugin integration to CocoaPods via
`flutter: config: enable-swift-package-manager: false` (Flutter >= 3.44 defaults
Swift Package Manager to on; two of the macOS plugins — media_kit_libs_macos_video,
media_kit_video — don't support it anyway), so that part is SDK-version-independent,
but the SDK binary itself still needs to be consistent across shells.

## Commands

```bash
flutter pub get              # install deps (run after pulling or editing pubspec.yaml)
flutter run -d macos         # launch the app locally (entry: lib/main.dart re-exports lib/app/main.dart)
flutter test                 # full unit & widget test suite
flutter test test/path/to/foo_test.dart   # single file
flutter test --plain-name "some test name"  # single test by name
flutter analyze              # static analysis (strict zero-issue workspace)
dart format lib test         # formatting (CI enforces formatting on changed non-generated Dart files)
dart run build_runner build --delete-conflicting-outputs   # regenerate *.g.dart (see below)
dart run build_runner watch --delete-conflicting-outputs   # codegen watch mode while iterating
./scripts/check_version_sync.sh  # verify pubspec.yaml version matches kCurrentAppVersion
./scripts/build_macos.sh     # pub get + codegen + release .app (bundles rqbit if installed)
./tools/build_dmg.sh         # the above + DMG via create-dmg
```

`flutter analyze` + `flutter test` are the local completion gates — run both before
considering work done. `.github/workflows/ci.yml` enforces version sync, codegen,
formatting on changed non-generated Dart files, shell script syntax (`bash -n`),
zero-issue `flutter analyze`, and `flutter test` on `main` pushes and PRs.
`.github/workflows/release.yml` builds and publishes macOS DMG, Windows zip, and
Android APKs on `v*` tags or manual dispatch.

## External tools (Homebrew) — local macOS dev

`flutter pub get` alone does not give you a full local macOS build:

- `brew install cocoapods` — `flutter run/build macos` needs `pod` to resolve plugin pods.
- `brew install rqbit` — `lib/data/torrent/rqbit_engine.dart` spawns `rqbit` as a sidecar
  process. `RqbitEngine.resolveBinaryPath` checks `ANIMEKO_RQBIT_PATH`, a bundled binary
  (`Contents/Resources/rqbit` on macOS or beside the executable on Windows), `PATH`, and
  common install locations (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.cargo/bin`). Release
  builds bundle `rqbit` automatically; local `flutter run` needs it installed locally (without
  it the app runs fine, only BT/magnet media sources fail). macOS App Sandbox is deliberately
  off so `Process.start` is allowed, and rqbit's loopback traffic bypasses the app proxy.
- `brew install create-dmg` — only `tools/build_dmg.sh` and the release workflow need it.

media_kit's libmpv arrives through the `media_kit_libs_video` pod — there is no
`brew install mpv` step.

## Codegen — you WILL need this

Generated `*.g.dart` files are checked into `lib/` alongside their sources.
If you add/edit any of the following, regenerate before compiling or testing:

- Any `@riverpod` annotated function/class (riverpod_generator) — every provider
  file has `part 'foo.g.dart';` at the top.
- `LocalDatabase` / Drift tables (`lib/data/local_database.dart` → `local_database.g.dart`).
- `@JsonSerializable` models (json_serializable).

Run `dart run build_runner build --delete-conflicting-outputs` after such edits.
Forgetting this is the most common source of confusing "undefined class/mixin"
errors in this codebase (e.g. `_$FooNotifier`, `$FooProvider`).

Note: this project uses **Riverpod 3.x** (`flutter_riverpod: 3.3.1`,
`riverpod_annotation: 4.0.2`) — API differs from Riverpod 2.x in ways that may
not match older training data/examples; check existing providers in
`lib/domain/**` for the current idiom (`@riverpod` functions/classes with `Ref`,
not `AutoDisposeProviderRef` etc.) before writing new ones from memory.

## Architecture — layered, mirrors the original KMP app

```
lib/
  app/       entrypoint (main.dart), go_router routes+redirects, theming, DI (ProviderContainer)
  domain/    UseCase/controller logic (Riverpod providers), business rules
  data/      Repository impls, hand-written dio API clients, Drift DB, shared_preferences/secure_storage wrappers
  platform/  platform-specific glue (browser launching, platform info)
  ui/        widgets/screens, one subdir per feature (auth, collection, common, download, home, player, rankings, schedule, search, settings, shell, subject)
```

`test/` mirrors this tree 1:1 (e.g. `lib/domain/auth/auth_controller.dart` ↔
`test/domain/auth/auth_controller_test.dart`) — put new tests in the matching path.

**Keep new `domain/` files pure Dart (no `package:flutter` imports)** so business
logic stays unit-testable without widget test scaffolding. Three existing files
(`domain/settings/seed_color_controller.dart`, `domain/settings/theme_mode_controller.dart`,
`domain/auth/auth_gate.dart`) are narrow exceptions for `Color`, `ThemeMode`, and
`BuildContext`.

There is **no OpenAPI-generated client** despite some doc comments mentioning
"the OpenAPI spec" (e.g. `lib/data/home/home_recommendations_api.dart`) — all
API clients in `data/` are hand-written `dio`-based classes. The migration
design doc originally proposed generating clients but Phase 1 shipped without
it; don't assume generated client code exists.

## Key conventions

- **State/DI**: Riverpod only, via `@riverpod` codegen (not manual `Provider`/
  `StateNotifierProvider` declarations). See any file in `lib/domain/**` for the pattern.
- **Routing**: `go_router`, declared in `lib/app/router.dart` (+ generated `router.g.dart`).
- **Local persistence**: Drift (`lib/data/local_database.dart`) for relational data,
  `shared_preferences` for plain settings, `flutter_secure_storage` for OAuth tokens
  (Bangumi access/refresh tokens — never store these in shared_preferences).
- **Video playback**: `media_kit` (libmpv-based). `MediaKit.ensureInitialized()` must
  run in `main()` before any `Player()` is constructed — see comments in `lib/app/main.dart`.
- **Auth flow**: Bangumi OAuth is server-hosted (the backend owns the redirect callback);
  the client only opens a browser via `url_launcher` and polls a `/result` endpoint.
  There is no local callback server/port and no custom URL scheme — don't reintroduce one.
- **Commit style**: Conventional Commits with scope, e.g. `feat(player): ...`,
  `fix(collection): ...`, `docs: ...`, `perf(subject): ...`. Match existing `git log`.

## Repo-specific dev workflow (superpowers SDD)

This repo is developed via the `subagent-driven-development` skill workflow:
design → plan → per-task subagent implementation → code review, with artifacts
persisted in two places:
- `docs/superpowers/specs/` and `docs/superpowers/plans/` — durable, dated design
  docs and implementation plans (check these before large features; a relevant
  plan may already exist).
- `.superpowers/sdd/` — ephemeral per-task briefs/reports/review diffs and a
  running `progress.md` log of completed tasks. Useful for recent history but
  not authoritative design documentation.

If asked to implement a feature that already has a doc under
`docs/superpowers/{specs,plans}/`, follow that plan rather than re-deriving the
approach from scratch.
