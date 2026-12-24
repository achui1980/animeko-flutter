# Cross-Platform DLNA Casting & Android Playback Network Readiness Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Enable cross-platform LAN DLNA/UPnP discovery and casting across macOS, Windows, and Android alongside macOS native AirPlay in a unified Cast sheet, configure Android cleartext HTTP + Wi-Fi multicast permissions, and filter desktop-only `mikan` sidecar BT sources on mobile platforms.

**Architecture:** A pure-Dart SSDP discovery service (`DlnaDiscoveryService`) and SOAP `AVTransport` session engine (`DlnaCastEngine`) emit the same `CastEvent` stream as `AirPlayCastChannel` into a unified dual-backend `CastController` (`CastBackend.airPlay` / `CastBackend.dlna`), reusing `LanCastProxyServer` for local/cookie/loopback streams. On the UI layer, `PlayerTopBar` opens a cross-platform `CastDeviceSheet` (hosting native `AirPlayButton` + DLNA list on macOS, and DLNA list on Windows/Android), while Android adds `usesCleartextTraffic="true"`, Wi-Fi multicast permissions, a lightweight `MulticastLock` `MethodChannel`, and OS-aware `mediaSourceCatalogForOs` filtering.

**Tech Stack:** Flutter 3.41.6 / Dart 3.11.4, Riverpod 3.x (`@riverpod` codegen), `dio` (direct LAN client bypassing app proxy), `dart:io` (`RawDatagramSocket`), `xml: ^7.0.1`, Kotlin (`WifiManager.MulticastLock`), `mocktail`, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-24-cross-platform-dlna-casting-design.md`

## Global Constraints

- Zero new third-party dependencies in `pubspec.yaml` (`xml: ^7.0.1`, `dio`, and `dart:io` are already present).
- Keep all files under `lib/domain/` 100% pure Dart (`no package:flutter` imports). Use `platformInfoProvider` (`lib/platform/platform_info.dart`) when checking OS in `lib/domain/`.
- LAN traffic (`DlnaDiscoveryService` description XML fetches and `DlnaCastEngine` SOAP `AVTransport` calls) MUST use a dedicated `Dio` configured with `IOHttpClientAdapter` (`client.findProxy = (_) => 'DIRECT'`) and 5-second connect/send/receive timeouts so user-configured HTTP/SOCKS proxies (Clash/V2Ray) never intercept `192.168.x.x` / `10.x.x.x` TV requests.
- `AndroidMulticastChannel` (`MethodChannel('animeko/android_multicast')`) MUST fail open silently (`MissingPluginException` / `PlatformException` caught) so desktop platforms and headless widget/unit tests never fail.
- Desktop platforms (`macos`, `windows`, `linux`) retain all 7 media sources (`anime1`, `xifan`, `agedm`, `omofun`, `dilidili`, `mikan`, `yinghua`); mobile platforms (`android`, `ios`) filter out `mikan` (which requires spawning a desktop `rqbit` process).
- Regenerate `*.g.dart` via `dart run build_runner build --delete-conflicting-outputs` whenever `@riverpod` files change.
- `flutter analyze` must report 0 issues and `flutter test` must pass with 0 failures and 0 hit-test warnings.

## File Map

- Modify: `android/app/src/main/AndroidManifest.xml`
- Modify: `android/app/src/main/kotlin/org/openani/animeko_flutter/MainActivity.kt`
- Create: `lib/data/play/android_multicast_channel.dart` (+ `lib/data/play/android_multicast_channel.g.dart`)
- Modify: `lib/data/settings/media_source_preferences_storage.dart`
- Modify: `lib/domain/media/media_registry.dart`
- Modify: `lib/ui/settings/media_source_management_sheet.dart`
- Modify: `lib/ui/settings/settings_screen.dart`
- Modify: `lib/domain/play/cast_eligibility.dart`
- Create: `lib/data/play/dlna_models.dart`
- Create: `lib/data/play/dlna_discovery_service.dart` (+ `lib/data/play/dlna_discovery_service.g.dart`)
- Create: `lib/data/play/dlna_cast_engine.dart` (+ `lib/data/play/dlna_cast_engine.g.dart`)
- Modify: `lib/domain/play/cast_state.dart`
- Modify: `lib/domain/play/cast_controller.dart` (+ `lib/domain/play/cast_controller.g.dart`)
- Modify: `lib/ui/player/airplay_button.dart`
- Modify: `lib/ui/player/player_top_bar.dart`
- Modify: `lib/ui/player/cast_placeholder.dart`
- Create: `lib/ui/player/cast_device_sheet.dart`
- Modify: `lib/ui/player/player_screen.dart`
- Tests:
  - Create: `test/data/play/android_multicast_channel_test.dart`
  - Modify: `test/data/settings/media_source_preferences_storage_test.dart`
  - Modify: `test/domain/media/media_registry_test.dart`
  - Modify: `test/ui/settings/media_source_management_sheet_test.dart`
  - Modify: `test/domain/play/cast_eligibility_test.dart`
  - Create: `test/data/play/dlna_models_test.dart`
  - Create: `test/data/play/dlna_discovery_service_test.dart`
  - Create: `test/data/play/dlna_cast_engine_test.dart`
  - Modify: `test/domain/play/cast_controller_test.dart`
  - Modify: `test/ui/player/player_top_bar_test.dart`
  - Modify: `test/ui/player/cast_placeholder_test.dart`
  - Create: `test/ui/player/cast_device_sheet_test.dart`
  - Modify: `test/ui/player/player_screen_test.dart`

---

### Task 1: Android Network Config, Native MulticastLock, & Mobile Media Source Filtering

**Files:**
- Modify: `android/app/src/main/AndroidManifest.xml`
- Modify: `android/app/src/main/kotlin/org/openani/animeko_flutter/MainActivity.kt`
- Create: `lib/data/play/android_multicast_channel.dart`
- Create: `lib/data/play/android_multicast_channel.g.dart` (generated)
- Modify: `lib/data/settings/media_source_preferences_storage.dart`
- Modify: `lib/domain/media/media_registry.dart`
- Modify: `lib/ui/settings/media_source_management_sheet.dart`
- Modify: `lib/ui/settings/settings_screen.dart`
- Test: `test/data/play/android_multicast_channel_test.dart`
- Test: `test/data/settings/media_source_preferences_storage_test.dart`
- Test: `test/domain/media/media_registry_test.dart`
- Test: `test/ui/settings/media_source_management_sheet_test.dart`

**Interfaces:**
- Consumes: `platformInfoProvider` / `PlatformInfo` (`lib/platform/platform_info.dart`)
- Produces:
  - `AndroidMulticastChannel` (`acquire()`, `release()`) and `androidMulticastChannelProvider` in `lib/data/play/android_multicast_channel.dart`
  - `bool supportsDesktopTorrentSidecar(String os)` and `List<MediaSourceDescriptor> mediaSourceCatalogForOs(String os)` in `lib/data/settings/media_source_preferences_storage.dart`

- [ ] **Step 1: Write failing unit & widget tests for `AndroidMulticastChannel` and mobile `mikan` filtering**

Create `test/data/play/android_multicast_channel_test.dart`:

```dart
import 'package:animeko_flutter/data/play/android_multicast_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidMulticastChannel', () {
    const methodChannel = MethodChannel('animeko/android_multicast');
    final calls = <String>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            calls.add(call.method);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
    });

    test('invokes acquire and release when platform is Android', () async {
      final channel = AndroidMulticastChannel(
        channel: methodChannel,
        isAndroid: () => true,
      );

      await channel.acquire();
      await channel.release();

      expect(calls, ['acquire', 'release']);
    });

    test('is a no-op when platform is not Android', () async {
      final channel = AndroidMulticastChannel(
        channel: methodChannel,
        isAndroid: () => false,
      );

      await channel.acquire();
      await channel.release();

      expect(calls, isEmpty);
    });

    test('fails open silently on MissingPluginException or PlatformException', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            throw PlatformException(code: 'ERR', message: 'unavailable');
          });
      final channel = AndroidMulticastChannel(
        channel: methodChannel,
        isAndroid: () => true,
      );

      await expectLater(channel.acquire(), completes);
      await expectLater(channel.release(), completes);
    });
  });
}
```

Append tests to `test/data/settings/media_source_preferences_storage_test.dart`:

```dart
  test('mediaSourceCatalogForOs includes mikan on desktop and hides mikan on mobile', () {
    expect(supportsDesktopTorrentSidecar('macos'), isTrue);
    expect(supportsDesktopTorrentSidecar('windows'), isTrue);
    expect(supportsDesktopTorrentSidecar('linux'), isTrue);
    expect(supportsDesktopTorrentSidecar('android'), isFalse);
    expect(supportsDesktopTorrentSidecar('ios'), isFalse);

    expect(
      mediaSourceCatalogForOs('windows').map((d) => d.id),
      contains('mikan'),
    );
    expect(
      mediaSourceCatalogForOs('android').map((d) => d.id),
      isNot(contains('mikan')),
    );
    expect(mediaSourceCatalogForOs('android'), hasLength(6));
  });
```

Append a test to `test/domain/media/media_registry_test.dart` (adding `import 'package:animeko_flutter/platform/platform_info.dart';`):

```dart
  test('mediaSourcesProvider omits mikan on Android where rqbit sidecar is unavailable', () {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        platformInfoProvider.overrideWithValue(
          const PlatformInfo(os: 'android', arch: 'arm64'),
        ),
      ],
    );
    addTearDown(container.dispose);

    final sources = container.read(mediaSourcesProvider);
    expect(sources.map((s) => s.id), [
      'anime1',
      'xifan',
      'agedm',
      'omofun',
      'dilidili',
    ]);
  });
```

Append a widget test to `test/ui/settings/media_source_management_sheet_test.dart` (adding `import 'package:animeko_flutter/platform/platform_info.dart';`):

```dart
  testWidgets('hides mikan source tile on Android', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformInfoProvider.overrideWithValue(
            const PlatformInfo(os: 'android', arch: 'arm64'),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MediaSourceManagementSheet(
              pingSource: (_) async => 50,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('source_switch_anime1')), findsOneWidget);
    expect(find.byKey(const Key('source_switch_mikan')), findsNothing);
  });
```

- [ ] **Step 2: Run tests to verify RED failure**

Run:
```bash
rtk flutter test test/data/play/android_multicast_channel_test.dart test/data/settings/media_source_preferences_storage_test.dart test/domain/media/media_registry_test.dart test/ui/settings/media_source_management_sheet_test.dart
```
Expected: FAIL (`android_multicast_channel.dart` missing, `mediaSourceCatalogForOs` undefined).

- [ ] **Step 3: Update Android manifest, Kotlin `MainActivity`, `AndroidMulticastChannel`, and mobile source filtering**

Update `android/app/src/main/AndroidManifest.xml` (lines 1-12):
- Add `<uses-permission android:name="android.permission.ACCESS_WIFI_STATE"/>` and `<uses-permission android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE"/>` right below `INTERNET`.
- Add `android:usesCleartextTraffic="true"` on `<application ...>`.

Update `android/app/src/main/kotlin/org/openani/animeko_flutter/MainActivity.kt`:

```kotlin
package org.openani.animeko_flutter

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "animeko/android_multicast",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquire" -> {
                    acquireMulticastLock()
                    result.success(null)
                }
                "release" -> {
                    releaseMulticastLock()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun acquireMulticastLock() {
        try {
            val lock = multicastLock ?: run {
                val wifiManager =
                    applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        ?: return
                wifiManager.createMulticastLock("animeko_dlna_ssdp").apply {
                    setReferenceCounted(false)
                    multicastLock = this
                }
            }
            if (!lock.isHeld) {
                lock.acquire()
            }
        } catch (_: Throwable) {
            // Best-effort on restricted ROMs or emulators without Wi-Fi service.
        }
    }

    private fun releaseMulticastLock() {
        try {
            val lock = multicastLock ?: return
            if (lock.isHeld) {
                lock.release()
            }
        } catch (_: Throwable) {
            // Ignore release errors.
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        releaseMulticastLock()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        releaseMulticastLock()
        super.onDestroy()
    }
}
```

Create `lib/data/play/android_multicast_channel.dart`:

```dart
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'android_multicast_channel.g.dart';

/// Acquires and releases Android's `WifiManager.MulticastLock` during SSDP
/// discovery so OEM ROMs deliver UDP discovery responses.
///
/// Safe no-op on non-Android platforms and in headless tests.
class AndroidMulticastChannel {
  AndroidMulticastChannel({
    MethodChannel? channel,
    bool Function()? isAndroid,
  }) : _channel = channel ?? const MethodChannel('animeko/android_multicast'),
       _isAndroid = isAndroid ?? (() => Platform.isAndroid);

  final MethodChannel _channel;
  final bool Function() _isAndroid;

  Future<void> acquire() async {
    if (!_isAndroid()) return;
    try {
      await _channel.invokeMethod<void>('acquire');
    } on MissingPluginException {
      // Headless tests or non-Android embedders.
    } on PlatformException {
      // Best-effort if Wi-Fi service is unavailable.
    }
  }

  Future<void> release() async {
    if (!_isAndroid()) return;
    try {
      await _channel.invokeMethod<void>('release');
    } on MissingPluginException {
      // Headless tests or non-Android embedders.
    } on PlatformException {
      // Best-effort cleanup.
    }
  }
}

@Riverpod(keepAlive: true)
AndroidMulticastChannel androidMulticastChannel(Ref ref) {
  return AndroidMulticastChannel();
}
```

Update `lib/data/settings/media_source_preferences_storage.dart`:
- Add helper functions right below `mediaSourceCatalog`:

```dart
/// Returns true on desktop platforms where the external `rqbit` sidecar binary
/// can be spawned (`Process.start`).
bool supportsDesktopTorrentSidecar(String os) =>
    os == 'macos' || os == 'windows' || os == 'linux';

/// Filters [mediaSourceCatalog] to sources supported on [os].
List<MediaSourceDescriptor> mediaSourceCatalogForOs(String os) {
  if (supportsDesktopTorrentSidecar(os)) return mediaSourceCatalog;
  return mediaSourceCatalog
      .where((descriptor) => descriptor.id != 'mikan')
      .toList(growable: false);
}
```

Update `lib/domain/media/media_registry.dart`:
- Import `../../data/settings/media_source_preferences_storage.dart` (already imported) and `../../platform/platform_info.dart`.
- In `allMediaSources(Ref ref)`, watch `final platform = ref.watch(platformInfoProvider);` and include `ref.watch(mikanRssMediaSourceProvider)` only when `supportsDesktopTorrentSidecar(platform.os)`.

Update `lib/ui/settings/media_source_management_sheet.dart`:
- Import `../../platform/platform_info.dart`.
- In `_MediaSourceManagementSheetState.build` and `_pingAll`: watch/read `final platform = ref.watch(platformInfoProvider);` and filter `orderedSourceIds` via `final allowedIds = mediaSourceCatalogForOs(platform.os).map((d) => d.id).toSet();` so mobile devices only render and ping supported HTTP sources, and map `ReorderableListView` indices back to `prefs.orderedSourceIds` (`final oldFullIdx = prefs.orderedSourceIds.indexOf(visibleIds[oldIndex]);` and compute `newFullIdx` safely before calling `reorder`).

Update `lib/ui/settings/settings_screen.dart`:
- Import `../../platform/platform_info.dart`.
- Compute `final availableCatalog = mediaSourceCatalogForOs(ref.watch(platformInfoProvider).os);` and `final enabledSources = availableCatalog.where((d) => sourcePreferences.isEnabled(d.id)).length;`, and update line 312 subtitle to `'已启用 $enabledSources / ${availableCatalog.length} 个片源 · 支持拖拽排序与连通性测速'`.

- [ ] **Step 4: Run codegen, tests, and analyzer**

Run:
```bash
rtk dart run build_runner build --delete-conflicting-outputs
rtk flutter test test/data/play/android_multicast_channel_test.dart test/data/settings/media_source_preferences_storage_test.dart test/domain/media/media_registry_test.dart test/ui/settings/media_source_management_sheet_test.dart test/ui/settings/settings_screen_test.dart
rtk flutter analyze
```
Expected: PASS, 0 analyze issues.

- [ ] **Step 5: Commit**

```bash
rtk git add android/app/src/main/AndroidManifest.xml android/app/src/main/kotlin/org/openani/animeko_flutter/MainActivity.kt lib/data/play/android_multicast_channel.dart lib/data/play/android_multicast_channel.g.dart lib/data/settings/media_source_preferences_storage.dart lib/domain/media/media_registry.dart lib/ui/settings/media_source_management_sheet.dart lib/ui/settings/settings_screen.dart test/data/play/android_multicast_channel_test.dart test/data/settings/media_source_preferences_storage_test.dart test/domain/media/media_registry_test.dart test/ui/settings/media_source_management_sheet_test.dart
rtk git commit -m "feat(platform): add Android cleartext/multicast config and filter mobile mikan source"
```

---

### Task 2: Cross-Platform `cast_eligibility.dart` Unlock

**Files:**
- Modify: `lib/domain/play/cast_eligibility.dart`
- Test: `test/domain/play/cast_eligibility_test.dart`

**Interfaces:**
- Produces:
  - `bool isDirectCastable(MediaPlaybackSource source)`
  - `bool isLanProxyCastable(MediaPlaybackSource source)`
  - `bool isCastable(MediaPlaybackSource source, {bool lanProxyAvailable = true})`
  - `MediaPlaybackSource? selectCastableSource(List<MediaPlaybackSource> candidates, {int preferredIndex = 0, bool lanProxyAvailable = true})`

- [ ] **Step 1: Update `test/domain/play/cast_eligibility_test.dart` for cross-platform cast eligibility**

Update `test/domain/play/cast_eligibility_test.dart`:
- Remove `isMacOS: () => true` / `isMacOS: () => false` calls and replace the old macOS-only rejection tests with cross-platform assertions verifying:
  - Direct HTTP sources (`XifanPlaybackSource`, `AgedmPlaybackSource`, `OmofunPlaybackSource`, `YinghuaPlaybackSource`, `DilidiliPlaybackSource`) are castable regardless of `lanProxyAvailable` (`true` or `false`).
  - `LocalFilePlaybackSource`, `Anime1PlaybackSource`, `TorrentPlaybackSource`, and loopback `http://127.0.0.1:...` sources return `true` when `lanProxyAvailable: true` and `false` when `lanProxyAvailable: false`.
  - `selectCastableSource` prefers the active candidate at `preferredIndex` if direct-castable, upgrades a LAN-proxied active candidate (`LocalFilePlaybackSource` / `TorrentPlaybackSource`) to a direct network sibling (`XifanPlaybackSource` / `AgedmPlaybackSource`) when present, falls back to the LAN-proxied candidate when `lanProxyAvailable: true`, and returns `null` when only LAN-proxied candidates exist and `lanProxyAvailable: false`.

- [ ] **Step 2: Run `test/domain/play/cast_eligibility_test.dart` to verify RED**

Run:
```bash
rtk flutter test test/domain/play/cast_eligibility_test.dart
```
Expected: FAIL (on Linux/Windows or parameter mismatch).

- [ ] **Step 3: Remove macOS-only gate from `lib/domain/play/cast_eligibility.dart`**

Update `lib/domain/play/cast_eligibility.dart`:
- Remove `dart:io` `Platform.isMacOS` / `_realIsMacOS` and the `isMacOS` parameter from `isCastable` and `selectCastableSource`, keeping `lib/domain/play/cast_eligibility.dart` 100% platform-agnostic pure Dart:

```dart
import '../../data/agedm/agedm_models.dart';
import '../../data/anime1/anime1_models.dart';
import '../../data/dilidili/dilidili_models.dart';
import '../../data/download/local_file_playback_source.dart';
import '../../data/omofun/omofun_models.dart';
import '../../data/torrent/torrent_playback_source.dart';
import '../../data/xifan/xifan_models.dart';
import '../../data/yinghua/yinghua_models.dart';
import '../media/media_source.dart';

/// Returns true when [source]'s raw URL can be fetched directly by a remote TV
/// (AirPlay or DLNA MediaRenderer) without routing through [LanCastProxyServer].
bool isDirectCastable(MediaPlaybackSource source) {
  switch (source) {
    case LocalFilePlaybackSource():
    case TorrentPlaybackSource():
    case Anime1PlaybackSource():
      return false;
    case XifanPlaybackSource(:final url):
    case AgedmPlaybackSource(:final url):
    case OmofunPlaybackSource(:final url):
    case YinghuaPlaybackSource(:final url):
    case DilidiliPlaybackSource(:final url):
      return _isNonLoopbackNetworkUrl(url);
  }
  return false;
}

/// Returns true when [source] can be exposed to a LAN TV via
/// [LanCastProxyServer] (local files, cookie-gated streams, BT loopback HTTP).
bool isLanProxyCastable(MediaPlaybackSource source) {
  switch (source) {
    case LocalFilePlaybackSource():
    case TorrentPlaybackSource():
      return true;
    case Anime1PlaybackSource(:final url):
      return _isHttpOrHttps(url);
    case XifanPlaybackSource(:final url):
    case AgedmPlaybackSource(:final url):
    case OmofunPlaybackSource(:final url):
    case YinghuaPlaybackSource(:final url):
    case DilidiliPlaybackSource(:final url):
      return _isHttpOrHttps(url) && !_isNonLoopbackNetworkUrl(url);
  }
  return false;
}

/// Returns true when [source] can be cast on the current device (via AirPlay or
/// DLNA), either directly or through [LanCastProxyServer].
bool isCastable(
  MediaPlaybackSource source, {
  bool lanProxyAvailable = true,
}) {
  if (isDirectCastable(source)) return true;
  return lanProxyAvailable && isLanProxyCastable(source);
}

/// Picks the best cast-compatible candidate from [candidates], preferring a
/// direct network CDN stream before falling back to a LAN-proxied source.
MediaPlaybackSource? selectCastableSource(
  List<MediaPlaybackSource> candidates, {
  int preferredIndex = 0,
  bool lanProxyAvailable = true,
}) {
  if (candidates.isEmpty) return null;
  if (preferredIndex >= 0 && preferredIndex < candidates.length) {
    final preferred = candidates[preferredIndex];
    if (isDirectCastable(preferred)) return preferred;
  }
  for (final candidate in candidates) {
    if (isDirectCastable(candidate)) return candidate;
  }
  if (!lanProxyAvailable) return null;
  if (preferredIndex >= 0 && preferredIndex < candidates.length) {
    final preferred = candidates[preferredIndex];
    if (isLanProxyCastable(preferred)) return preferred;
  }
  for (final candidate in candidates) {
    if (isLanProxyCastable(candidate)) return candidate;
  }
  return null;
}

bool _isHttpOrHttps(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
  final scheme = uri.scheme.toLowerCase();
  return scheme == 'http' || scheme == 'https';
}

bool _isNonLoopbackNetworkUrl(String rawUrl) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return false;
  final scheme = uri.scheme.toLowerCase();
  if (scheme != 'http' && scheme != 'https') return false;
  final host = uri.host.toLowerCase();
  if (host == 'localhost' || host == '127.0.0.1' || host == '::1') {
    return false;
  }
  return true;
}
```

- [ ] **Step 4: Run tests and analyzer**

Run:
```bash
rtk flutter test test/domain/play/cast_eligibility_test.dart
rtk flutter analyze
```
Expected: PASS, 0 analyze issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/domain/play/cast_eligibility.dart test/domain/play/cast_eligibility_test.dart
rtk git commit -m "feat(cast): enable cast eligibility across macOS, Windows, and Android"
```

---

### Task 3: `DlnaDevice`, UPnP/SOAP XML Codec, & SSDP `DlnaDiscoveryService`

**Files:**
- Create: `lib/data/play/dlna_models.dart`
- Create: `lib/data/play/dlna_discovery_service.dart`
- Create: `lib/data/play/dlna_discovery_service.g.dart` (generated)
- Test: `test/data/play/dlna_models_test.dart`
- Test: `test/data/play/dlna_discovery_service_test.dart`

**Interfaces:**
- Consumes: `AndroidMulticastChannel` / `androidMulticastChannelProvider` (`lib/data/play/android_multicast_channel.dart`)
- Produces:
  - `DlnaDevice` (`usn`, `friendlyName`, `manufacturer`, `modelName`, `locationUrl`, `avTransportControlUrl`, `serviceType`)
  - `DlnaPositionInfo` (`relTimeMs`, `trackDurationMs`) & `DlnaTransportState` (`playing`, `paused`, `stopped`, `transitioning`, `noMediaPresent`, `other`)
  - `DlnaXmlCodec` (`parseDeviceDescription`, `buildSoapEnvelope`, `buildSetAvTransportUriBody`, `buildPlayBody`, `buildPauseBody`, `buildSeekBody`, `buildStopBody`, `buildGetPositionInfoBody`, `buildGetTransportInfoBody`, `parsePositionInfo`, `parseTransportState`, `formatRelTime`, `parseRelTimeMs`)
  - `DlnaDiscoveryService` (`discover({Duration timeout = const Duration(seconds: 4)})`) & `dlnaDiscoveryServiceProvider`
  - `Dio createDirectLanDio({Duration timeout = const Duration(seconds: 5)})`

- [ ] **Step 1: Write failing unit tests for `DlnaXmlCodec` and `DlnaDiscoveryService`**

Create `test/data/play/dlna_models_test.dart` testing:
1. `DlnaXmlCodec.parseDeviceDescription` extracts `friendlyName`, `manufacturer`, `modelName`, `serviceType` (`urn:schemas-upnp-org:service:AVTransport:1` or `:2`), and resolves relative `controlURL` (`/upnp/control/rendertransport1`, `MediaRenderer/AVTransport/Control`, or `<URLBase>`) against `locationUrl` (`http://192.168.1.88:49152/description.xml`).
2. Returns `null` when XML is malformed or has no `AVTransport` service (e.g., a router `WANIPConnection` IGD description).
3. `DlnaXmlCodec.buildSetAvTransportUriBody` escapes `&`, `<`, `>`, `"`, and `'` both in `CurrentURI` (`http://example.com/live.m3u8?token=a&b=1`) and inside `CurrentURIMetaData` DIDL-Lite XML (`葬送的芙莉莲 <01> & "ED"`), and parses back as valid XML via `XmlDocument.parse`.
4. `DlnaXmlCodec.formatRelTime` & `parseRelTimeMs` round-trip `0` -> `'00:00:00'`, `90000` -> `'00:01:30'`, `5432100` -> `'01:30:32'`, and handle fractional seconds (`'00:02:05.450'` -> `125450`) and `'NOT_IMPLEMENTED'` / `'-00:00:01'` -> `0`.
5. `DlnaXmlCodec.parsePositionInfo` & `parseTransportState` parse standard UPnP SOAP responses (`PLAYING`, `PAUSED_PLAYBACK`, `STOPPED`, `TRANSITIONING`, `NO_MEDIA_PRESENT`).

Create `test/data/play/dlna_discovery_service_test.dart` testing:
1. `parseSsdpHeaders` extracts case-insensitive `LOCATION` and `USN` headers from raw SSDP HTTP/1.1 `200 OK` UDP datagrams.
2. `DlnaDiscoveryService.discover` acquires `AndroidMulticastChannel` before scanning and releases it when the stream is cancelled or finishes, sends SSDP `M-SEARCH` datagrams for `AVTransport:1` and `MediaRenderer:1`, deduplicates duplicate UDP responses from the same `USN` / `LOCATION`, fetches description XML via the injected `Dio`, emits discovered `DlnaDevice` snapshots sorted by `friendlyName`, and ignores unreachable or non-renderer devices without failing the stream.

- [ ] **Step 2: Run tests to verify RED**

Run:
```bash
rtk flutter test test/data/play/dlna_models_test.dart test/data/play/dlna_discovery_service_test.dart
```
Expected: FAIL (`dlna_models.dart` and `dlna_discovery_service.dart` missing).

- [ ] **Step 3: Implement `lib/data/play/dlna_models.dart` and `lib/data/play/dlna_discovery_service.dart`**

Implement `lib/data/play/dlna_models.dart`:
- `DlnaDevice`: immutable value object (`usn`, `friendlyName`, `manufacturer`, `modelName`, `locationUrl`, `avTransportControlUrl`, `serviceType` defaulting to `'urn:schemas-upnp-org:service:AVTransport:1'`, `operator ==` / `hashCode` keyed by `avTransportControlUrl` + `usn`).
- `DlnaXmlCodec`:
  - Uses `package:xml/xml.dart` (`XmlDocument.parse`, namespace-agnostic `localName` matching so vendor prefixes `s:`, `u:`, `upnp:`, `dc:` all work).
  - Resolves `controlURL` against `<URLBase>` (if non-empty valid URI) or `Uri.parse(locationUrl).resolve(rawControlUrl)`. Rejects non-`http`/`https` schemes.
  - Escapes XML entities via `_escapeXml(String)` (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`); for `CurrentURIMetaData`, builds valid DIDL-Lite XML (`object.item.videoItem`, `<dc:title>`) and XML-escapes that string into `<CurrentURIMetaData>...</CurrentURIMetaData>`.
  - Formats/parses `HH:MM:SS` (`formatRelTime` / `parseRelTimeMs`), `DlnaPositionInfo`, and `DlnaTransportState`.
- `createDirectLanDio({Duration timeout = const Duration(seconds: 5)})`: creates a `Dio(BaseOptions(connectTimeout: timeout, sendTimeout: timeout, receiveTimeout: timeout, responseType: ResponseType.plain))` with `IOHttpClientAdapter(createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT')`.

Implement `lib/data/play/dlna_discovery_service.dart`:
- Injectable socket factory (`Future<DlnaUdpSocket> Function()` wrapping `RawDatagramSocket.bind(InternetAddress.anyIPv4, 0, reuseAddress: true)`) so unit tests can drive deterministic fake UDP sockets without real LAN multicast!
- Sends 2 bursts (`0ms` and `800ms`) of SSDP `M-SEARCH` to `239.255.255.250:1900` for `urn:schemas-upnp-org:service:AVTransport:1` and `urn:schemas-upnp-org:device:MediaRenderer:1` (`MX: 2`, `MAN: "ssdp:discover"`).
- Parses `LOCATION` (`http://` / `https://`) and `USN` from incoming UDP datagrams, deduplicates in-flight `location` + `usn` fetches, fetches device XML via direct LAN `Dio`, parses via `DlnaXmlCodec.parseDeviceDescription`, and emits progressive `List<DlnaDevice>` snapshots until `timeout` (`4s`) or stream cancellation, always closing the socket and calling `_multicastChannel.release()` in cleanup.
- Provides `@Riverpod(keepAlive: true) DlnaDiscoveryService dlnaDiscoveryService(Ref ref)`.

- [ ] **Step 4: Run codegen, unit tests, and analyzer**

Run:
```bash
rtk dart run build_runner build --delete-conflicting-outputs
rtk flutter test test/data/play/dlna_models_test.dart test/data/play/dlna_discovery_service_test.dart
rtk flutter analyze
```
Expected: PASS, 0 analyze issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/data/play/dlna_models.dart lib/data/play/dlna_discovery_service.dart lib/data/play/dlna_discovery_service.g.dart test/data/play/dlna_models_test.dart test/data/play/dlna_discovery_service_test.dart
rtk git commit -m "feat(cast): add pure-Dart DLNA SSDP discovery and UPnP XML/SOAP codec"
```

---

### Task 4: `DlnaCastEngine` (SOAP `AVTransport` Session, Polling, Seek, & Disconnect)

**Files:**
- Create: `lib/data/play/dlna_cast_engine.dart`
- Create: `lib/data/play/dlna_cast_engine.g.dart` (generated)
- Test: `test/data/play/dlna_cast_engine_test.dart`

**Interfaces:**
- Consumes: `DlnaDevice`, `DlnaXmlCodec`, `createDirectLanDio` (`lib/data/play/dlna_models.dart`), `CastEvent` / `CastEventType` (`lib/data/play/cast_event.dart`)
- Produces:
  - `DlnaCastEngine`:
    - `Stream<CastEvent> get events`
    - `DlnaDevice? get activeDevice`
    - `Future<void> startCast({required DlnaDevice device, required String url, String title = '', int positionMs = 0})`
    - `Future<void> play()`
    - `Future<void> pause()`
    - `Future<void> seek(int positionMs)`
    - `Future<void> stop({bool emitDeactivated = true})`
    - `void dispose()`
  - `dlnaCastEngineProvider` (`@Riverpod(keepAlive: true)`)

- [ ] **Step 1: Write failing tests in `test/data/play/dlna_cast_engine_test.dart` using a local fake UPnP HTTP server**

Create `test/data/play/dlna_cast_engine_test.dart` with a real loopback `HttpServer` (`InternetAddress.loopbackIPv4, 0`) acting as an `AVTransport` SOAP endpoint:
1. `startCast` posts `SetAVTransportURI` (`SOAPAction: "urn:schemas-upnp-org:service:AVTransport:1#SetAVTransportURI"`) followed by `Play`, emits `CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视')`, and when `positionMs > 2000` sends `Seek` (`REL_TIME`, `'00:01:30'`).
2. Periodic polling (`pollInterval: const Duration(milliseconds: 40)` in tests) posts `GetPositionInfo` + `GetTransportInfo` and emits `CastEvent(type: CastEventType.progress, positionMs: 95000, durationMs: 1440000, isPlaying: true)`.
3. If the TV ignores the initial pre-playing `Seek` (first `PLAYING` poll still reports `relTimeMs < 2000` while target was `90000`), `DlnaCastEngine` retries `Seek('00:01:30')` once automatically.
4. `pause()`, `play()`, and `seek(120000)` send the corresponding SOAP actions (`Pause`, `Play`, `Seek` `'00:02:00'`).
5. `stop()` sends SOAP `Stop`, cancels polling, clears `activeDevice`, and emits `CastEvent(type: CastEventType.deactivated, lastPositionMs: 95000)`.
6. When the TV transitions from `PLAYING` to `STOPPED` externally (e.g. user pressed Back on TV remote after playback started), `DlnaCastEngine` cancels polling and emits `CastEvent(type: CastEventType.deactivated, lastPositionMs: ...)`.
7. When `SetAVTransportURI` returns HTTP 500 SOAP Fault, or 3 consecutive polls fail with network/HTTP errors, `DlnaCastEngine` emits `CastEvent(type: CastEventType.failed, reason: ...)`.

- [ ] **Step 2: Run `test/data/play/dlna_cast_engine_test.dart` to verify RED**

Run:
```bash
rtk flutter test test/data/play/dlna_cast_engine_test.dart
```
Expected: FAIL (`dlna_cast_engine.dart` missing).

- [ ] **Step 3: Implement `lib/data/play/dlna_cast_engine.dart`**

Implement `lib/data/play/dlna_cast_engine.dart`:
- Constructor accepts optional `Dio? dio` (defaults to `createDirectLanDio()`), `Duration pollInterval = const Duration(seconds: 1)`, and `DateTime Function() now = DateTime.now`.
- Uses a session generation counter (`int _sessionGen = 0`) so stale poll responses from an earlier cast session or episode switch are discarded cleanly.
- `_postSoapAction(DlnaDevice device, String action, String innerBody)`: posts UTF-8 XML with headers:
  - `'Content-Type': 'text/xml; charset="utf-8"'`
  - `'SOAPAction': '"${device.serviceType}#$action"'`
- `startCast`:
  - Increments `_sessionGen`, cancels previous `_pollTimer` (without emitting a spurious `deactivated` event when switching episodes on the same or new device).
  - Sends `SetAVTransportURI` and `Play`. If either throws, clears `_activeDevice`, emits `CastEvent(type: CastEventType.failed, reason: 'DLNA 投屏启动失败：$error')`, and rethrows.
  - Emits `CastEvent(type: CastEventType.activated, deviceName: device.friendlyName)` when switching from inactive or changing device.
  - If `positionMs > 2000`, records `_pendingInitialSeekMs = positionMs` and attempts an immediate best-effort `Seek` (`formatRelTime(positionMs)`); if the first `PLAYING` poll still reports `relTimeMs < 2000` while `_pendingInitialSeekMs != null`, sends one retry `Seek` and clears `_pendingInitialSeekMs`.
  - Starts periodic `_pollTimer` (`pollInterval`).
- `_pollOnce(int gen)`:
  - Guarded against overlapping in-flight polls (`_pollingInFlight`).
  - Queries `GetPositionInfo` and `GetTransportInfo`. Resets `_consecutivePollFailures = 0` on success.
  - Updates `_lastKnownPositionMs` / `_lastDurationMs`.
  - Tracks `bool _hasObservedPlaying`: once `transportState == DlnaTransportState.playing || transportState == DlnaTransportState.paused`, sets `_hasObservedPlaying = true`.
  - If `_hasObservedPlaying && transportState == DlnaTransportState.stopped` and `now().difference(_sessionStartedAt) > const Duration(seconds: 5)` and `_lastDurationMs > 0 && _lastKnownPositionMs < _lastDurationMs - 3000` (external stop) OR at natural end: wait — note how `PlayerScreen` handles episode end during cast! Look at `PlayerScreen`: `_checkAutoMarkForProgress` marks watched at 85%, while if the user exits on TV remote (`STOPPED`), emitting `CastEventType.deactivated(lastPositionMs: _lastKnownPositionMs)` cleanly exits cast mode and resumes local player! Specifically, whenever `_hasObservedPlaying && transportState == DlnaTransportState.stopped` (outside the 5s startup/episode-switch grace window), cancel polling, clear `_activeDevice`, and emit `CastEvent(type: CastEventType.deactivated, lastPositionMs: _lastKnownPositionMs)`.
  - Otherwise emit `CastEvent(type: CastEventType.progress, positionMs: pos.relTimeMs, durationMs: pos.trackDurationMs, isPlaying: transportState == DlnaTransportState.playing || transportState == DlnaTransportState.transitioning)`.
  - On exception: increment `_consecutivePollFailures`; when `>= 3`, cancel polling, clear `_activeDevice`, and emit `CastEvent(type: CastEventType.failed, reason: 'DLNA 设备连接中断')`.
- `stop({bool emitDeactivated = true})`: increments `_sessionGen`, cancels `_pollTimer`, captures `device = _activeDevice` and `lastPos = _lastKnownPositionMs`, clears `_activeDevice = null`, sends best-effort SOAP `Stop` (`catchError((_) {})`), and if `emitDeactivated && device != null`, emits `CastEvent(type: CastEventType.deactivated, lastPositionMs: lastPos)`.
- `@Riverpod(keepAlive: true) DlnaCastEngine dlnaCastEngine(Ref ref)` disposes on `ref.onDispose`.

- [ ] **Step 4: Run codegen, unit tests, and analyzer**

Run:
```bash
rtk dart run build_runner build --delete-conflicting-outputs
rtk flutter test test/data/play/dlna_cast_engine_test.dart
rtk flutter analyze
```
Expected: PASS, 0 analyze issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/data/play/dlna_cast_engine.dart lib/data/play/dlna_cast_engine.g.dart test/data/play/dlna_cast_engine_test.dart
rtk git commit -m "feat(cast): add DlnaCastEngine for SOAP AVTransport playback, seek, and polling"
```

---

### Task 5: Dual-Backend `CastState` & `CastController`

**Files:**
- Modify: `lib/domain/play/cast_state.dart`
- Modify: `lib/domain/play/cast_controller.dart`
- Modify: `lib/domain/play/cast_controller.g.dart` (generated)
- Test: `test/domain/play/cast_controller_test.dart`

**Interfaces:**
- Consumes: `AirPlayCastChannel` / `airPlayCastChannelProvider`, `DlnaCastEngine` / `dlnaCastEngineProvider`, `DlnaDevice` (`lib/data/play/dlna_models.dart`), `CastEvent` (`lib/data/play/cast_event.dart`)
- Produces:
  - `enum CastBackend { airPlay, dlna }` and `CastState.backend` (`lib/domain/play/cast_state.dart`)
  - `CastController` methods (`lib/domain/play/cast_controller.dart`):
    - `DlnaDevice? get activeDlnaDevice`
    - `Future<void> startDlnaCast({required DlnaDevice device, required String url, String title = '', int positionMs = 0})`
    - `Future<void> startCastOnActiveBackend({required String url, Map<String, String> headers = const {}, String title = '', int positionMs = 0})`
    - `Future<void> play()`
    - `Future<void> pause()`
    - `Future<void> seek(int positionMs)`
    - `Future<void> stop()`

- [ ] **Step 1: Expand `test/domain/play/cast_controller_test.dart` with dual-backend tests**

Update `test/domain/play/cast_controller_test.dart` (mocking both `AirPlayCastChannel` and `DlnaCastEngine`):
1. Keep all existing AirPlay event tests passing and assert `state.backend == CastBackend.airPlay` when AirPlay activates.
2. Add DLNA activation, progress, deactivation, and failure tests verifying `state.backend == CastBackend.dlna`, `play()` / `pause()` / `seek(ms)` / `stop()` delegate to `DlnaCastEngine` when `backend == CastBackend.dlna` and to `AirPlayCastChannel` when `backend == CastBackend.airPlay`.
3. Test `startCastOnActiveBackend`: delegates to `AirPlayCastChannel.startCast(url, headers, positionMs)` when `backend == CastBackend.airPlay` and to `DlnaCastEngine.startCast(device: activeDevice, url: url, title: title, positionMs: positionMs)` when `backend == CastBackend.dlna`.
4. Test mutual exclusion:
   - When AirPlay is active and `startDlnaCast(...)` is called, `AirPlayCastChannel.clearPreparedCast()` is called and `state` switches cleanly to `CastBackend.dlna` without an intermediate `deactivated` event from AirPlay clobbering the new DLNA session.
   - When DLNA is active and AirPlay emits `CastEventType.activated`, `DlnaCastEngine.stop(emitDeactivated: false)` is called and `state` switches to `CastBackend.airPlay`.

- [ ] **Step 2: Run `test/domain/play/cast_controller_test.dart` to verify RED**

Run:
```bash
rtk flutter test test/domain/play/cast_controller_test.dart
```
Expected: FAIL (`CastBackend`, `startDlnaCast`, `play`, `pause`, `seek`, `stop` undefined).

- [ ] **Step 3: Implement `CastBackend` in `lib/domain/play/cast_state.dart` and dual-backend `CastController` in `lib/domain/play/cast_controller.dart`**

 Verify `lib/domain/play/cast_state.dart` and `lib/domain/play/cast_controller.dart` have **zero `package:flutter` imports**!
- In `lib/domain/play/cast_state.dart`:
  - Add `enum CastBackend { airPlay, dlna }`.
  - Add `final CastBackend? backend;` to `CastState` (`const CastState({this.status = CastStatus.idle, this.backend, ...})`), include `backend` in `copyWith` (with `bool clearBackend = false` when returning to `idle`/`failed` or explicit nullable handling), `operator ==`, and `hashCode`.
- In `lib/domain/play/cast_controller.dart`:
  - Subscribe in `build()` to both `ref.watch(airPlayCastChannelProvider).events` (`_onEvent(event, CastBackend.airPlay)`) and `ref.watch(dlnaCastEngineProvider).events` (`_onEvent(event, CastBackend.dlna)`), cancelling both subscriptions on `ref.onDispose`.
  - Ignore `deactivated` / `progress` events from an inactive backend (e.g., if `state.backend == CastBackend.dlna` and a late `AirPlay` `deactivated` event arrives, ignore it!).
  - When `CastEventType.activated` arrives from `CastBackend.airPlay` while `state.backend == CastBackend.dlna`, call `unawaited(ref.read(dlnaCastEngineProvider).stop(emitDeactivated: false))`.
  - Implement `startDlnaCast`, `startCastOnActiveBackend`, `play`, `pause`, `seek`, and `stop` (for AirPlay `stop()`, call `await airPlay.clearPreparedCast()` and transition state to `CastState(status: CastStatus.idle, lastKnownPositionMs: state.positionMs)` if AirPlay was active; for DLNA `stop()`, call `await dlna.stop(emitDeactivated: true)`).

- [ ] **Step 4: Run codegen, unit tests, and analyzer**

Run:
```bash
rtk dart run build_runner build --delete-conflicting-outputs
rtk flutter test test/domain/play/cast_controller_test.dart
rtk flutter analyze
```
Expected: PASS, 0 analyze issues, and `grep "package:flutter" lib/domain/play/cast_state.dart lib/domain/play/cast_controller.dart` returns 0 matches.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/domain/play/cast_state.dart lib/domain/play/cast_controller.dart lib/domain/play/cast_controller.g.dart test/domain/play/cast_controller_test.dart
rtk git commit -m "feat(cast): unify AirPlay and DLNA backends in CastController"
```

---

### Task 6: Unified Cast UI Components (`AirPlayButton`, `PlayerTopBar`, `CastPlaceholder`, `CastDeviceSheet`)

**Files:**
- Modify: `lib/ui/player/airplay_button.dart`
- Modify: `lib/ui/player/player_top_bar.dart`
- Modify: `lib/ui/player/cast_placeholder.dart`
- Create: `lib/ui/player/cast_device_sheet.dart`
- Test: `test/ui/player/player_top_bar_test.dart`
- Test: `test/ui/player/cast_placeholder_test.dart`
- Test: `test/ui/player/cast_device_sheet_test.dart`

**Interfaces:**
- Consumes: `CastController` / `castControllerProvider`, `CastState`, `CastBackend`, `DlnaDiscoveryService` / `dlnaDiscoveryServiceProvider`, `DlnaDevice`, `AirPlayButton`, `platformInfoProvider`
- Produces:
  - `AirPlayButton({..., bool deferUntilRouteSettled = false})` (`lib/ui/player/airplay_button.dart`)
  - `PlayerTopBar({..., VoidCallback? onOpenCastSheet})` with `Key('cast-top-bar-button')` and idle label `'投屏'` / active label `'投屏中 · $deviceName'` (`lib/ui/player/player_top_bar.dart`)
  - `CastPlaceholder({..., VoidCallback? onDisconnect})` with `Key('cast-disconnect-button')` (`'结束投屏'`) (`lib/ui/player/cast_placeholder.dart`)
  - `CastDeviceSheet({required ValueChanged<DlnaDevice> onSelectDlnaDevice, VoidCallback? onDisconnect})` (`lib/ui/player/cast_device_sheet.dart`)

- [ ] **Step 1: Write failing widget tests for `PlayerTopBar`, `CastPlaceholder`, and `CastDeviceSheet`**

1. Update `test/ui/player/player_top_bar_test.dart`:
   - Assert `find.byKey(const Key('cast-top-bar-button'))` renders `'投屏'` when idle, invokes `onOpenCastSheet` when tapped, and renders `'投屏中 · Apple TV'` when `isCasting: true`.
2. Update `test/ui/player/cast_placeholder_test.dart`:
   - Add test verifying `Key('cast-disconnect-button')` (`'结束投屏'`) renders when `onDisconnect` is provided and invokes `onDisconnect` on tap.
3. Create `test/ui/player/cast_device_sheet_test.dart` testing:
   - On Windows/Android (`PlatformInfo(os: 'windows', arch: 'x64')` / `PlatformInfo(os: 'android', arch: 'arm64')`): hides the macOS AirPlay section (`find.byType(AirPlayButton)` is `findsNothing`), runs `DlnaDiscoveryService.discover()`, renders discovered `DlnaDevice` rows (`'客厅小米电视'`, `'书房索尼电视'`), and invokes `onSelectDlnaDevice(device)` when tapped.
   - On macOS (`PlatformInfo(os: 'macos', arch: 'arm64')`): renders BOTH the AirPlay section (`AirPlayButton`) and the DLNA device list.
   - Tapping `Key('cast-rescan-button')` (`'重新扫描'`) restarts discovery and updates the device list.
   - When `castControllerProvider` is actively casting (`CastStatus.casting`), shows active device banner + `Key('sheet-cast-disconnect-button')` (`'结束投屏'`) which invokes `onDisconnect`.

- [ ] **Step 2: Run widget tests to verify RED**

Run:
```bash
rtk flutter test test/ui/player/player_top_bar_test.dart test/ui/player/cast_placeholder_test.dart test/ui/player/cast_device_sheet_test.dart
```
Expected: FAIL (`cast_device_sheet.dart` missing, `onOpenCastSheet` / `onDisconnect` undefined).

- [ ] **Step 3: Implement updates to `AirPlayButton`, `PlayerTopBar`, `CastPlaceholder`, and create `CastDeviceSheet`**

1. Update `lib/ui/player/airplay_button.dart`:
   - Add `final bool deferUntilRouteSettled;` (default `false`).
   - When `deferUntilRouteSettled` is `true`, listen to `ModalRoute.of(context)?.animation`: while `animation != null && !animation.isCompleted`, report `setButtonVisible(false)`; as soon as `animation.status == AnimationStatus.completed` (or immediately if `animation == null || animation.isCompleted`), schedule `_syncNativeOverlay()` with true visibility so macOS's native `NSView` overlay lands at the settled bottom-sheet coordinates! Remove any animation listener cleanly in `dispose()`.
2. Update `lib/ui/player/player_top_bar.dart`:
   - Add `final VoidCallback? onOpenCastSheet;` to `PlayerTopBar`.
   - Replace `AirPlayButton(...)` in the right corner with a pure-Flutter `_CastTopBarCapsule` (`key: const Key('cast-top-bar-button')`, `Icons.cast_connected_rounded` when `isCasting` else `Icons.cast_rounded`, label `isCasting ? (castingDeviceName != null && castingDeviceName!.isNotEmpty ? '投屏中 · $castingDeviceName' : '投屏中') : '投屏'`, `onTap: onOpenCastSheet`).
3. Update `lib/ui/player/cast_placeholder.dart`:
   - Add `final VoidCallback? onDisconnect;`.
   - Update subtitle to `'点击下方“结束投屏”或右上角投屏按钮可切回本机播放'`.
   - Render `Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: [...])` containing both `'选集 / 换源'` (`if (onOpenEpisodes != null)`) and `'结束投屏'` (`if (onDisconnect != null) OutlinedButton.icon(key: const Key('cast-disconnect-button'), onPressed: onDisconnect, icon: const Icon(Icons.cast_connected_rounded, size: 18), label: const Text('结束投屏'))`).
4. Create `lib/ui/player/cast_device_sheet.dart`:
   - `ConsumerStatefulWidget` (`key: const Key('cast-device-sheet')`).
   - Watches `platformInfoProvider` (`final showAirPlay = platform.os == 'macos';`) and `castControllerProvider`.
   - Starts `ref.read(dlnaDiscoveryServiceProvider).discover()` in `initState`, exposing a `'重新扫描'` `TextButton.icon` (`Key('cast-rescan-button')`) and scanning indicator. Cancels the discovery stream subscription in `dispose()`.
   - Also listens to `castControllerProvider`: if AirPlay transitions from non-casting to `CastStatus.casting` while the sheet is open (`next.backend == CastBackend.airPlay`), automatically pops the sheet (`if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();`).
   - Renders:
     - Sheet header `'选择投屏设备'` + close icon button.
     - Active cast card when `castState.status == CastStatus.casting` (`'当前正在投屏到 ${castState.deviceName ?? "外部设备"}'` + `FilledButton.tonalIcon` `Key('sheet-cast-disconnect-button')` `'结束投屏'`).
     - macOS-only `'系统隔空播放 (AirPlay)'` card hosting `AirPlayButton(visible: true, deferUntilRouteSettled: true, isCasting: castState.status == CastStatus.casting && castState.backend == CastBackend.airPlay, deviceName: castState.deviceName)`.
     - `'局域网电视 / 盒子 (DLNA)'` section header + `'重新扫描'` button + device `ListTile`s (or empty hint `'未发现局域网投屏设备，请确认电视/盒子与当前设备处于同一 Wi-Fi 并已开启 DLNA 投屏'` once scan finishes empty).

- [ ] **Step 4: Run widget tests and analyzer**

Run:
```bash
rtk flutter test test/ui/player/player_top_bar_test.dart test/ui/player/cast_placeholder_test.dart test/ui/player/cast_device_sheet_test.dart
rtk flutter analyze
```
Expected: PASS, 0 analyze issues.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/ui/player/airplay_button.dart lib/ui/player/player_top_bar.dart lib/ui/player/cast_placeholder.dart lib/ui/player/cast_device_sheet.dart test/ui/player/player_top_bar_test.dart test/ui/player/cast_placeholder_test.dart test/ui/player/cast_device_sheet_test.dart
rtk git commit -m "feat(ui): add unified CastDeviceSheet, top-bar cast capsule, and disconnect button"
```

---

### Task 7: `PlayerScreen` End-to-End Dual-Backend Integration & Widget Tests

**Files:**
- Modify: `lib/ui/player/player_screen.dart`
- Modify: `test/ui/player/player_screen_test.dart`

**Interfaces:**
- Consumes: `CastController` / `castControllerProvider`, `CastBackend`, `DlnaDiscoveryService` / `dlnaDiscoveryServiceProvider`, `DlnaDevice`, `CastDeviceSheet`, `PlayerTopBar.onOpenCastSheet`, `CastPlaceholder.onDisconnect`, `selectCastableSource`

- [ ] **Step 1: Update existing AirPlay assertions and write new DLNA end-to-end widget tests in `test/ui/player/player_screen_test.dart`**

In `test/ui/player/player_screen_test.dart`:
1. Update the two legacy string assertions from Task 6's copy unification:
   - Line ~1148: `expect(find.text('AirPlay 投屏'), findsOneWidget);` -> `expect(find.text('投屏'), findsOneWidget);`
   - Line ~1195-1209: update `'不支持直接 AirPlay 投屏'` -> `'不支持直接投屏'` (and verify unsupported-cast hint now works on non-macOS `TargetPlatform.android` / `TargetPlatform.windows` too!).
2. Add `_FakeDlnaDiscoveryService` and `_FakeDlnaCastEngine` (extending/implementing `DlnaDiscoveryService` and `DlnaCastEngine`) in `test/ui/player/player_screen_test.dart` and wire optional parameters into `buildHarness`.
3. Add 3 comprehensive widget integration tests in `test/ui/player/player_screen_test.dart`:
   - **Test A (DLNA discovery -> connect -> progress -> seek -> disconnect -> local resume)**:
     - Pump `PlayerScreen` with `XifanPlaybackSource('https://cdn.example.com/ep1.m3u8')` and a fake `DlnaDevice(friendlyName: '客厅小米电视', ...)`.
     - Tap `Key('cast-top-bar-button')` (`'投屏'`) -> `CastDeviceSheet` opens and lists `'客厅小米电视'`.
     - Tap `'客厅小米电视'` -> `CastDeviceSheet` closes, `_FakeDlnaCastEngine.startCast` is called once with `'https://cdn.example.com/ep1.m3u8'`, local `fakePlatform` pauses, and `CastPlaceholder` shows `'正在投屏到 客厅小米电视'` + `'结束投屏'`.
     - Emit `CastEvent(type: CastEventType.progress, positionMs: 120000, durationMs: 1440000, isPlaying: true)` on `_FakeDlnaCastEngine`, then tap `Key('cast-disconnect-button')` (`'结束投屏'`) -> `_FakeDlnaCastEngine.stop` is called, `CastPlaceholder` disappears, and local `fakePlatform` seeks to `Duration(seconds: 120)` and resumes playing!
   - **Test B (DLNA casting with `LocalFilePlaybackSource` via `LanCastProxyServer`)**:
     - Pump `PlayerScreen` with `LocalFilePlaybackSource('/tmp/offline_ep1.mp4')` and `_FakeLanCastProxyServer`.
     - Open `CastDeviceSheet` and tap `'客厅小米电视'` -> `_FakeDlnaCastEngine.startCast` receives `'http://192.168.1.50:54321/cast/token-1/stream'`!
   - **Test C (Episode switch during active DLNA cast)**:
     - While casting Episode 1 on DLNA (`'客厅小米电视'`), tap next episode -> Episode 2 automatically calls `_FakeDlnaCastEngine.startCast` with Episode 2's URL at `positionMs: 0` without dropping out of cast mode!

- [ ] **Step 2: Run `test/ui/player/player_screen_test.dart` to verify RED**

Run:
```bash
rtk flutter test test/ui/player/player_screen_test.dart
```
Expected: FAIL (`onOpenCastSheet` not wired, DLNA cast not routed through `CastController`).

- [ ] **Step 3: Wire `CastController`, `CastDeviceSheet`, and `CastPlaceholder.onDisconnect` in `lib/ui/player/player_screen.dart`**

Update `lib/ui/player/player_screen.dart`:
1. Route all active-cast playback controls through `ref.read(castControllerProvider.notifier)`:
   - NowPlaying remote command callbacks (lines ~378, 380, 396, 404, 422), OP/ED skip seek (`_performSkipSeek` line ~744), `_skipIntro` (line ~1234), `_openCandidate` pending undo restore seek (line ~1967), and `CastPlaceholder` `onPlayPause` / `onSeek`: replace `_castChannel.play()` / `_castChannel.pause()` / `_castChannel.seek(...)` with `ref.read(castControllerProvider.notifier).play()` / `.pause()` / `.seek(...)`!
   - Keep `_castChannel` specifically for macOS AirPlay pre-staging (`_syncPreparedCastCandidate` `prepareCast` / `clearPreparedCast`) and hiding native `AVRoutePickerView` on mini-player/dispose (`_castChannel.setButtonVisible(false)`).
2. Add `Future<void> _openCastSheet()` and `Future<void> _handleSelectDlnaDevice(DlnaDevice device)`:
   - `_openCastSheet()` sets `_modalSheetOpen = true`, opens `showModalBottomSheet` with `CastDeviceSheet(onSelectDlnaDevice: (device) { Navigator.of(sheetContext).pop(); unawaited(_handleSelectDlnaDevice(device)); }, onDisconnect: () { Navigator.of(sheetContext).pop(); unawaited(_disconnectCast()); })`, and resets `_modalSheetOpen = false` + `_scheduleHideControls()` when closed.
   - `_handleSelectDlnaDevice(DlnaDevice device)`: resolves the best castable candidate via `selectCastableSource(_candidates!, preferredIndex: _candidateIndex, lanProxyAvailable: !_lanProxyUnavailable)` and `_resolveCastTarget(target, allowPrepareTorrent: true)`. Calls `await ref.read(castControllerProvider.notifier).startDlnaCast(device: device, url: resolved.url, title: _headerTitle(), positionMs: _player.state.position.inMilliseconds)`. On error, shows SnackBar `'投屏启动失败：$e'`.
   - `_disconnectCast()`: calls `await ref.read(castControllerProvider.notifier).stop();`.
3. Update `ref.listen(castControllerProvider, (previous, next) { ... })` and `_handleResolvedCandidates`:
   - When `next.status == CastStatus.casting && previous?.status != CastStatus.casting`:
     - Always exit mini-player if needed, cancel `_hideControlsTimer`, `_syncWakelock(isPlaying: false)`, `unawaited(_player.pause())`, and `setState` (`_controlsVisible = true`, `_castIsPlaying = next.isPlaying`).
     - **Only** call `unawaited(_startCastingOnActiveBackend(target, initialPositionMs: _player.state.position.inMilliseconds))` here when `next.backend == CastBackend.airPlay` (because for `CastBackend.dlna`, `_handleSelectDlnaDevice` already invoked `startDlnaCast` which emitted `activated`!).
   - In `_handleResolvedCandidates` (lines ~1855-1871, when switching episodes while `castControllerProvider.status == CastStatus.casting` is ALREADY active): call `unawaited(_startCastingOnActiveBackend(target, initialPositionMs: 0))` so **both** `CastBackend.airPlay` and `CastBackend.dlna` automatically advance the TV to the new episode!
4. Update `showUnsupportedCastHint` and `_showUnsupportedCastHint()`:
   - Remove `Platform.isMacOS &&` from `showUnsupportedCastHint` (line ~2389) so Windows and Android also display the `'不可投屏'` capsule when LAN proxy is unavailable for offline/BT streams.
   - Update `_showUnsupportedCastHint()` SnackBar copy to `'当前片源不支持直接投屏，请在选集面板切换至稀饭 / AGE / OmoFun 片源'`.
5. Pass `onOpenCastSheet: _openCastSheet` to `PlayerTopBar` and `onDisconnect: _disconnectCast` to `CastPlaceholder`.

- [ ] **Step 4: Run full verification gates**

Run:
```bash
rtk dart format lib test
rtk ./scripts/check_version_sync.sh
rtk flutter analyze
rtk flutter test
```
Expected: 0 format diffs, version sync OK, `flutter analyze` reports `No issues found!`, and full `flutter test` suite passes with 0 warnings.

- [ ] **Step 5: Commit**

```bash
rtk git add lib/ui/player/player_screen.dart test/ui/player/player_screen_test.dart
rtk git commit -m "feat(player): integrate unified DLNA + AirPlay casting sheet and controls"
```
