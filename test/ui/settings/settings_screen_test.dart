// test/ui/settings/settings_screen_test.dart
import 'package:animeko_flutter/app/theme/app_theme.dart';
import 'package:animeko_flutter/data/cache/image_disk_cache.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/data/user/user_models.dart';
import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/settings/app_update_controller.dart';
import 'package:animeko_flutter/domain/settings/download_settings_controller.dart';
import 'package:animeko_flutter/domain/settings/dynamic_color_controller.dart';
import 'package:animeko_flutter/domain/settings/proxy_settings_controller.dart';
import 'package:animeko_flutter/domain/settings/seed_color_controller.dart';
import 'package:animeko_flutter/domain/settings/theme_mode_controller.dart';
import 'package:animeko_flutter/domain/user/self_user_controller.dart';
import 'package:animeko_flutter/platform/browser_launcher.dart';
import 'package:animeko_flutter/platform/platform_info.dart';
import 'package:animeko_flutter/ui/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated('user-1');
}

class _FakeThemeModeController extends ThemeModeController {
  @override
  Future<ThemeMode> build() async => ThemeMode.dark;
}

class _FakeProxySettingsController extends ProxySettingsController {
  @override
  Future<String?> build() async => 'http://127.0.0.1:2222';
}

class _FakeDynamicColorController extends DynamicColorController {
  bool? setUseDynamicColorCalledWith;

  @override
  Future<bool> build() async => false;

  @override
  Future<void> setUseDynamicColor(bool enabled) async {
    setUseDynamicColorCalledWith = enabled;
    state = AsyncData(enabled);
  }
}

class _FakeSeedColorController extends SeedColorController {
  Color? setSeedColorCalledWith;

  @override
  Future<Color> build() async => kSeedColor;

  @override
  Future<void> setSeedColor(Color color) async {
    setSeedColorCalledWith = color;
    state = AsyncData(color);
  }
}

class _FakeDownloadSettingsController extends DownloadSettingsController {
  @override
  Future<String> build() async => '/Users/alice/Downloads/animeko';
}

class _FakeImageDiskCache extends ImageDiskCache {
  _FakeImageDiskCache({int initialBytes = 0}) : _bytes = initialBytes;

  int _bytes;
  int clearCallCount = 0;

  @override
  Future<int> getCacheSizeBytes() async => _bytes;

  @override
  Future<void> clear() async {
    clearCallCount++;
    _bytes = 0;
  }
}

class _StubAppUpdateController extends AppUpdateController {
  _StubAppUpdateController(this._nextResult);

  final AppUpdateState _nextResult;

  @override
  AppUpdateState build() => const AppUpdateIdle(currentVersion: '1.2.1');

  @override
  Future<AppUpdateState> checkForUpdate() async {
    state = _nextResult;
    return _nextResult;
  }
}

const _user = SelfUser(
  id: 'u1',
  nickname: 'Alice',
  hasPassword: true,
  isBangumiSessionValid: true,
);

Widget _wrap({
  _FakeDynamicColorController? dynamicColorController,
  _FakeSeedColorController? seedColorController,
  _FakeImageDiskCache? imageDiskCache,
  Future<int> Function()? getBtTempCacheSizeBytes,
  Future<void> Function()? clearBtTempCache,
  AppUpdateController Function()? appUpdateControllerFactory,
  BrowserLauncher? browserLauncher,
}) {
  final router = GoRouter(
    initialLocation: '/settings',
    routes: [
      GoRoute(
        path: '/settings',
        builder: (context, state) => SettingsScreen(
          getBtTempCacheSizeBytes: getBtTempCacheSizeBytes ?? () async => 0,
          clearBtTempCache: clearBtTempCache,
        ),
      ),
      GoRoute(
        path: '/settings/proxy',
        builder: (context, state) => const Scaffold(body: Text('PROXY PAGE')),
      ),
      GoRoute(
        path: '/downloads',
        builder: (context, state) =>
            const Scaffold(body: Text('DOWNLOADS PAGE')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(() => _FakeAuthController()),
      themeModeControllerProvider.overrideWith(
        () => _FakeThemeModeController(),
      ),
      proxySettingsControllerProvider.overrideWith(
        () => _FakeProxySettingsController(),
      ),
      dynamicColorControllerProvider.overrideWith(
        () => dynamicColorController ?? _FakeDynamicColorController(),
      ),
      seedColorControllerProvider.overrideWith(
        () => seedColorController ?? _FakeSeedColorController(),
      ),
      downloadSettingsControllerProvider.overrideWith(
        () => _FakeDownloadSettingsController(),
      ),
      imageDiskCacheProvider.overrideWithValue(
        imageDiskCache ?? _FakeImageDiskCache(),
      ),
      if (appUpdateControllerFactory != null)
        appUpdateControllerProvider.overrideWith(appUpdateControllerFactory),
      if (browserLauncher != null)
        browserLauncherProvider.overrideWithValue(browserLauncher),
      selfUserProvider.overrideWith((ref) async => _user),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('opens source management from settings', (tester) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('open_media_source_management_tile'));
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    expect(find.text('已启用 6 / 7 个片源 · 支持拖拽排序与连通性测速'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ping_all_sources_button')), findsOneWidget);
  });

  testWidgets('shows 5 / 6 enabled sources subtitle on Android', (
    tester,
  ) async {
    final base = _wrap() as ProviderScope;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base.overrides,
          platformInfoProvider.overrideWithValue(
            const PlatformInfo(os: 'android', arch: 'arm64-v8a'),
          ),
        ],
        child: base.child,
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('open_media_source_management_tile'));
    await tester.scrollUntilVisible(
      tile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    expect(find.text('已启用 5 / 6 个片源 · 支持拖拽排序与连通性测速'), findsOneWidget);
  });

  test('formatCacheByteSize formats bytes, KB, MB, and GB accurately', () {
    expect(formatCacheByteSize(0), '0 B');
    expect(formatCacheByteSize(512), '512 B');
    expect(formatCacheByteSize(2048), '2.0 KB');
    expect(formatCacheByteSize((12.4 * 1024 * 1024).round()), '12.4 MB');
    expect(formatCacheByteSize(2 * 1024 * 1024 * 1024), '2.00 GB');
  });

  testWidgets(
    'shows the persisted theme mode, proxy address, and account summary',
    (tester) async {
      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      final radioGroup = tester.widget<RadioGroup<ThemeMode>>(
        find.byType(RadioGroup<ThemeMode>),
      );
      expect(radioGroup.groupValue, ThemeMode.dark);
      expect(find.text('Alice'), findsOneWidget);

      await tester.ensureVisible(
        find.text('http://127.0.0.1:2222', skipOffstage: false),
      );
      await tester.pump();
      expect(find.text('http://127.0.0.1:2222'), findsOneWidget);
    },
  );

  testWidgets('tapping the proxy entry navigates to /settings/proxy', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('代理设置', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('代理设置'));
    await tester.pumpAndSettle();

    expect(find.text('PROXY PAGE'), findsOneWidget);
  });

  testWidgets('toggling the dynamic-color switch calls setUseDynamicColor', (
    tester,
  ) async {
    final dynamicColorController = _FakeDynamicColorController();
    await tester.pumpWidget(
      _wrap(dynamicColorController: dynamicColorController),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(SwitchListTile, '跟随系统取色'));
    await tester.pumpAndSettle();

    expect(dynamicColorController.setUseDynamicColorCalledWith, true);
  });

  testWidgets('tapping a seed color swatch calls setSeedColor', (tester) async {
    final seedColorController = _FakeSeedColorController();
    await tester.pumpWidget(_wrap(seedColorController: seedColorController));
    await tester.pumpAndSettle();

    final swatchKey = ValueKey('seed_color_${seedColorPresets[1].toARGB32()}');
    await tester.ensureVisible(find.byKey(swatchKey, skipOffstage: false));
    await tester.pump();
    await tester.tap(find.byKey(swatchKey));
    await tester.pumpAndSettle();

    expect(seedColorController.setSeedColorCalledWith, seedColorPresets[1]);
  });

  testWidgets(
    'displays formatted image and BT cache sizes and clears both caches on tap',
    (tester) async {
      final imageCache = _FakeImageDiskCache(
        initialBytes: (12.4 * 1024 * 1024).round(),
      );
      int btBytes = 25 * 1024 * 1024;
      int btClearCalls = 0;

      await tester.pumpWidget(
        _wrap(
          imageDiskCache: imageCache,
          getBtTempCacheSizeBytes: () async => btBytes,
          clearBtTempCache: () async {
            btClearCalls++;
            btBytes = 0;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('清理图片缓存', skipOffstage: false));
      await tester.pump();
      expect(find.text('12.4 MB'), findsOneWidget);
      expect(find.text('25.0 MB'), findsOneWidget);

      await tester.tap(find.text('清理图片缓存'));
      await tester.pumpAndSettle();
      expect(imageCache.clearCallCount, 1);
      expect(find.text('图片缓存已清理'), findsOneWidget);

      await tester.ensureVisible(find.text('清理 BT 缓存', skipOffstage: false));
      await tester.pump();
      await tester.tap(find.text('清理 BT 缓存'));
      await tester.pumpAndSettle();
      expect(btClearCalls, 1);
      expect(find.text('0 B'), findsNWidgets(2));
    },
  );

  testWidgets('tapping keyboard shortcuts entry opens KeyboardShortcutsSheet', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap());
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('键盘快捷键一览', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('键盘快捷键一览'));
    await tester.pumpAndSettle();

    expect(find.text('Space'), findsOneWidget);
    expect(find.text('播放 / 暂停'), findsOneWidget);
  });

  testWidgets(
    'check update opens release dialog and launches browser when update is available',
    (tester) async {
      Uri? openedUri;
      final launcher = BrowserLauncher(
        launch: (uri) async {
          openedUri = uri;
          return true;
        },
      );

      await tester.pumpWidget(
        _wrap(
          browserLauncher: launcher,
          appUpdateControllerFactory: () => _StubAppUpdateController(
            const AppUpdateAvailable(
              currentVersion: '1.2.1',
              latestVersion: '1.3.0',
              releaseNotes: '支持内置 rqbit 与设置中心升级',
              releaseUrl:
                  'https://github.com/achui1980/animeko-flutter/releases/tag/v1.3.0',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('检查更新', skipOffstage: false));
      await tester.pump();
      expect(find.text('当前版本 v1.2.1'), findsOneWidget);

      await tester.tap(find.text('检查更新'));
      await tester.pumpAndSettle();

      expect(find.text('发现新版本 v1.3.0'), findsOneWidget);
      expect(find.text('支持内置 rqbit 与设置中心升级'), findsOneWidget);

      await tester.tap(find.text('前往下载'));
      await tester.pumpAndSettle();

      expect(
        openedUri.toString(),
        'https://github.com/achui1980/animeko-flutter/releases/tag/v1.3.0',
      );
    },
  );

  testWidgets('check update shows Chinese snackbar when already up to date', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        appUpdateControllerFactory: () => _StubAppUpdateController(
          const AppUpdateUpToDate(
            currentVersion: '1.2.1',
            latestVersion: '1.2.1',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('检查更新', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();

    expect(find.text('当前已是最新版本（v1.2.1）'), findsOneWidget);
  });

  testWidgets('check update shows Chinese error snackbar on network error', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        appUpdateControllerFactory: () => _StubAppUpdateController(
          const AppUpdateError(
            currentVersion: '1.2.1',
            message: '网络连接失败，请检查网络或代理设置后重试',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('检查更新', skipOffstage: false));
    await tester.pump();
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();

    expect(find.text('网络连接失败，请检查网络或代理设置后重试'), findsOneWidget);
  });

  testWidgets('integrates PlaybackPreferencesSection inside SettingsScreen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'playback_pref_default_speed': 1.5,
      'playback_pref_resolution': '2160p',
    });
    final prefs = await SharedPreferences.getInstance();
    final storage = PlaybackPreferencesStorage(prefs);

    final base = _wrap() as ProviderScope;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...base.overrides,
          playbackPreferencesStorageProvider.overrideWith(
            (ref) async => storage,
          ),
        ],
        child: base.child,
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('播放与片源偏好', skipOffstage: false));
    await tester.pump();
    expect(find.text('1.5x'), findsOneWidget);
    expect(find.text('2160p (4K)'), findsOneWidget);
  });
}
