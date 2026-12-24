// lib/ui/settings/settings_screen.dart
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/cache/image_disk_cache.dart';
import '../../data/settings/media_source_preferences_storage.dart';
import '../../data/torrent/rqbit_engine.dart';
import '../../domain/settings/app_update_controller.dart';
import '../../domain/settings/download_settings_controller.dart';
import '../../domain/settings/dynamic_color_controller.dart';
import '../../domain/settings/proxy_settings_controller.dart';
import '../../domain/settings/seed_color_controller.dart';
import '../../domain/settings/theme_mode_controller.dart';
import '../../platform/browser_launcher.dart';
import '../../platform/platform_info.dart';
import 'account_summary_section.dart';
import 'keyboard_shortcuts_sheet.dart';
import 'media_source_management_sheet.dart';
import 'playback_preferences_sheet.dart';
import 'settings_split_group.dart';

/// Formats a byte count into a compact human-readable string (e.g. `12.4 MB`).
String formatCacheByteSize(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Grouped-list settings page. The account summary (avatar, nickname,
/// sign-out) lives at the top, followed by appearance, playback/source
/// preferences, network proxy, storage/cache management, shortcuts, and
/// version/update controls.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.selectDirectory = getDirectoryPath,
    this.getBtTempCacheSizeBytes = RqbitEngine.getTempCacheSizeBytes,
    this.clearBtTempCache,
  });

  final Future<String?> Function({String? initialDirectory}) selectDirectory;
  final Future<int> Function() getBtTempCacheSizeBytes;
  final Future<void> Function()? clearBtTempCache;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  int? _imageCacheBytes;
  int? _btCacheBytes;
  bool _clearingImageCache = false;
  bool _clearingBtCache = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshCacheSizes());
  }

  Future<void> _refreshCacheSizes() async {
    int imageBytes = 0;
    int btBytes = 0;
    try {
      imageBytes = await ref.read(imageDiskCacheProvider).getCacheSizeBytes();
    } catch (_) {}
    try {
      btBytes = await widget.getBtTempCacheSizeBytes();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _imageCacheBytes = imageBytes;
      _btCacheBytes = btBytes;
    });
  }

  Future<void> _handleClearImageCache() async {
    if (_clearingImageCache) return;
    setState(() => _clearingImageCache = true);
    try {
      await ref.read(imageDiskCacheProvider).clear();
      await _refreshCacheSizes();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('图片缓存已清理')));
    } finally {
      if (mounted) {
        setState(() => _clearingImageCache = false);
      }
    }
  }

  Future<void> _handleClearBtCache() async {
    if (_clearingBtCache) return;
    setState(() => _clearingBtCache = true);
    try {
      if (widget.clearBtTempCache != null) {
        await widget.clearBtTempCache!();
      } else {
        try {
          await ref.read(rqbitEngineProvider).shutdown();
        } catch (_) {}
        await RqbitEngine.cleanupStaleTempDirs();
      }
      await _refreshCacheSizes();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('BT 临时缓存已清理')));
    } finally {
      if (mounted) {
        setState(() => _clearingBtCache = false);
      }
    }
  }

  Future<void> _handleCheckForUpdate() async {
    final result = await ref
        .read(appUpdateControllerProvider.notifier)
        .checkForUpdate();
    if (!mounted) return;

    switch (result) {
      case AppUpdateAvailable():
        await _showUpdateAvailableDialog(result);
      case AppUpdateUpToDate():
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('当前已是最新版本（v${result.currentVersion}）')),
        );
      case AppUpdateError():
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(result.message)));
      case AppUpdateIdle():
      case AppUpdateChecking():
        break;
    }
  }

  Future<void> _showUpdateAvailableDialog(AppUpdateAvailable update) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('发现新版本 v${update.latestVersion}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前版本：v${update.currentVersion}  →  最新版本：v${update.latestVersion}',
                  style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(dialogContext).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: SingleChildScrollView(
                    child: SelectableText(update.releaseNotes),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('稍后'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.of(dialogContext).pop();
                await ref.read(browserLauncherProvider).open(update.releaseUrl);
              },
              icon: const Icon(Icons.open_in_new, size: 18),
              label: const Text('前往下载'),
            ),
          ],
        );
      },
    );
  }

  String _buildVersionSubtitle(AppUpdateState updateState) {
    final base = '当前版本 v${updateState.currentVersion}';
    return switch (updateState) {
      AppUpdateIdle() => base,
      AppUpdateChecking() => '$base · 正在检查更新...',
      AppUpdateUpToDate() => '$base · 已是最新版本',
      AppUpdateAvailable(:final latestVersion) =>
        '$base · 发现新版本 v$latestVersion',
      AppUpdateError(:final message) => '$base · $message',
    };
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeControllerProvider);
    final proxy = ref.watch(proxySettingsControllerProvider);
    final useDynamicColor =
        ref.watch(dynamicColorControllerProvider).value ?? false;
    final seedColor = ref.watch(seedColorControllerProvider).value;
    final downloadDirectory = ref.watch(downloadSettingsControllerProvider);
    final updateState = ref.watch(appUpdateControllerProvider);
    final isCheckingUpdate = updateState is AppUpdateChecking;
    final sourcePreferences =
        ref.watch(mediaSourcePreferencesProvider).value ??
        MediaSourcePreferences.defaults();
    final availableCatalog = mediaSourceCatalogForOs(
      ref.watch(platformInfoProvider).os,
    );
    final enabledSources = availableCatalog
        .where((d) => sourcePreferences.isEnabled(d.id))
        .length;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        cacheExtent: 2000,
        padding: const EdgeInsets.all(16),
        children: [
          const AccountSummarySection(),
          const SizedBox(height: 16),
          SettingsSplitGroup(
            title: '通用',
            children: [
              themeMode.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, stack) =>
                    ListTile(title: Text('加载主题设置失败：$error')),
                data: (mode) => RadioGroup<ThemeMode>(
                  groupValue: mode,
                  onChanged: (value) => _setThemeMode(ref, value),
                  child: const Column(
                    children: [
                      RadioListTile<ThemeMode>(
                        title: Text('跟随系统'),
                        value: ThemeMode.system,
                      ),
                      RadioListTile<ThemeMode>(
                        title: Text('浅色'),
                        value: ThemeMode.light,
                      ),
                      RadioListTile<ThemeMode>(
                        title: Text('深色'),
                        value: ThemeMode.dark,
                      ),
                    ],
                  ),
                ),
              ),
              SwitchListTile(
                title: const Text('跟随系统取色'),
                subtitle: const Text('Material You 动态配色（如平台支持）'),
                value: useDynamicColor,
                onChanged: (value) => ref
                    .read(dynamicColorControllerProvider.notifier)
                    .setUseDynamicColor(value),
              ),
              if (seedColor != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: IgnorePointer(
                    ignoring: useDynamicColor,
                    child: Opacity(
                      opacity: useDynamicColor ? 0.4 : 1.0,
                      child: Wrap(
                        spacing: 12,
                        children: seedColorPresets
                            .map(
                              (preset) => _SeedColorSwatch(
                                key: ValueKey(
                                  'seed_color_${preset.toARGB32()}',
                                ),
                                color: preset,
                                selected:
                                    preset.toARGB32() == seedColor.toARGB32(),
                                onTap: () => ref
                                    .read(seedColorControllerProvider.notifier)
                                    .setSeedColor(preset),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const PlaybackPreferencesSection(),
          const SizedBox(height: 16),
          SettingsSplitGroup(
            title: '网络',
            children: [
              ListTile(
                key: const Key('open_media_source_management_tile'),
                title: const Text('片源管理与测速'),
                subtitle: Text(
                  '已启用 $enabledSources / ${availableCatalog.length} 个片源 · 支持拖拽排序与连通性测速',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const MediaSourceManagementSheet(),
                ),
              ),
              ListTile(
                title: const Text('代理设置'),
                subtitle: Text(proxy.value ?? '未设置'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/settings/proxy'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsSplitGroup(
            title: '存储与缓存',
            children: [
              ListTile(
                title: const Text('封面图片缓存'),
                subtitle: Text(
                  _imageCacheBytes != null
                      ? formatCacheByteSize(_imageCacheBytes!)
                      : '计算中...',
                ),
                trailing: FilledButton.tonal(
                  onPressed: _clearingImageCache
                      ? null
                      : _handleClearImageCache,
                  child: const Text('清理图片缓存'),
                ),
              ),
              ListTile(
                title: const Text('BT 临时缓存'),
                subtitle: Text(
                  _btCacheBytes != null
                      ? formatCacheByteSize(_btCacheBytes!)
                      : '计算中...',
                ),
                trailing: FilledButton.tonal(
                  onPressed: _clearingBtCache ? null : _handleClearBtCache,
                  child: const Text('清理 BT 缓存'),
                ),
              ),
              ListTile(
                title: const Text('下载目录'),
                subtitle: Text(downloadDirectory.value ?? '加载中'),
                trailing: const Icon(Icons.folder_open),
                onTap: downloadDirectory.hasValue
                    ? () async {
                        final path = await widget.selectDirectory(
                          initialDirectory: downloadDirectory.value,
                        );
                        if (path != null) {
                          await ref
                              .read(downloadSettingsControllerProvider.notifier)
                              .setDownloadDirectory(path);
                        }
                      }
                    : null,
              ),
              ListTile(
                title: const Text('下载管理'),
                subtitle: const Text('查看与管理离线下载剧集'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/downloads'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsSplitGroup(
            title: '帮助与关于',
            children: [
              ListTile(
                leading: const Icon(Icons.keyboard_outlined),
                title: const Text('键盘快捷键一览'),
                subtitle: const Text('查看桌面端播放器全部快捷键'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showKeyboardShortcutsSheet(context),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('关于 AniMeow'),
                subtitle: Text(_buildVersionSubtitle(updateState)),
                trailing: FilledButton.tonal(
                  onPressed: isCheckingUpdate ? null : _handleCheckForUpdate,
                  child: const Text('检查更新'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _setThemeMode(WidgetRef ref, ThemeMode? mode) {
    if (mode == null) return;
    ref.read(themeModeControllerProvider.notifier).setThemeMode(mode);
  }
}

/// A single selectable circular swatch in the seed-color palette picker.
class _SeedColorSwatch extends StatelessWidget {
  const _SeedColorSwatch({
    super.key,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: selected
              ? Border.all(
                  color: Theme.of(context).colorScheme.onSurface,
                  width: 2,
                )
              : null,
        ),
        child: selected
            ? Icon(
                Icons.check,
                color: color.computeLuminance() > 0.5
                    ? Colors.black
                    : Colors.white,
              )
            : null,
      ),
    );
  }
}
