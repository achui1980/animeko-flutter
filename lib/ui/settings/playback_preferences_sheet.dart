// lib/ui/settings/playback_preferences_sheet.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/playback_preferences_storage.dart';
import '../../domain/settings/playback_speed_controller.dart';
import 'settings_split_group.dart';

/// Option descriptor used by [PlaybackPreferencesSheet].
class PlaybackPreferenceOption<T> {
  const PlaybackPreferenceOption({
    required this.value,
    required this.label,
    this.subtitle,
  });

  final T value;
  final String label;
  final String? subtitle;
}

const List<PlaybackPreferenceOption<double>> kPlaybackSpeedOptions = [
  PlaybackPreferenceOption(value: 0.75, label: '0.75x'),
  PlaybackPreferenceOption(value: 1.0, label: '1.0x'),
  PlaybackPreferenceOption(value: 1.25, label: '1.25x'),
  PlaybackPreferenceOption(value: 1.5, label: '1.5x'),
  PlaybackPreferenceOption(value: 2.0, label: '2.0x'),
];

const List<PlaybackPreferenceOption<String>> kPreferredResolutionOptions = [
  PlaybackPreferenceOption(value: '2160p', label: '2160p (4K)'),
  PlaybackPreferenceOption(value: '1080p', label: '1080p'),
  PlaybackPreferenceOption(value: '720p', label: '720p'),
  PlaybackPreferenceOption(value: 'auto', label: '自动'),
];

const List<PlaybackPreferenceOption<String>> kPreferredSubtitleLangOptions = [
  PlaybackPreferenceOption(value: 'any', label: '不限'),
  PlaybackPreferenceOption(value: 'chs', label: '简体中文'),
  PlaybackPreferenceOption(value: 'cht', label: '繁体中文'),
];

const List<PlaybackPreferenceOption<String>> kPreferredCodecOptions = [
  PlaybackPreferenceOption(value: 'any', label: '不限'),
  PlaybackPreferenceOption(value: 'avc', label: 'AVC (H.264 兼容性优先/投屏推荐)'),
  PlaybackPreferenceOption(value: 'hevc', label: 'HEVC (H.265 高画质)'),
];

final List<PlaybackPreferenceOption<Anime4kPreset>> kAnime4kPresetOptions = [
  for (final preset in Anime4kPreset.values)
    PlaybackPreferenceOption(
      value: preset,
      label: preset.label,
      subtitle: preset.description,
    ),
];

String formatSubtitleStyleSummary(SubtitleStylePreferences style) {
  final assSuffix = style.overrideAss ? ' · 覆盖 ASS' : '';
  return '字号 ${style.fontSize} · 描边 ${style.borderSize.toStringAsFixed(1)} · 位置 ${style.verticalPosition}%$assSuffix';
}

String formatPlaybackSpeedLabel(double speed) {
  for (final option in kPlaybackSpeedOptions) {
    if ((option.value - speed).abs() < 0.001) {
      return option.label;
    }
  }
  return '${speed}x';
}

String formatPreferredResolutionLabel(String value) {
  for (final option in kPreferredResolutionOptions) {
    if (option.value == value) return option.label;
  }
  return '1080p';
}

String formatPreferredSubtitleLangLabel(String value) {
  for (final option in kPreferredSubtitleLangOptions) {
    if (option.value == value) return option.label;
  }
  return '不限';
}

String formatPreferredCodecLabel(String value) {
  for (final option in kPreferredCodecOptions) {
    if (option.value == value) return option.label;
  }
  return '不限';
}

/// Modal bottom sheet for selecting a single playback or media-source option.
class PlaybackPreferencesSheet<T> extends StatelessWidget {
  const PlaybackPreferencesSheet({
    super.key,
    required this.title,
    required this.options,
    required this.selectedValue,
  });

  final String title;
  final List<PlaybackPreferenceOption<T>> options;
  final T selectedValue;

  static Future<T?> show<T>(
    BuildContext context, {
    required String title,
    required List<PlaybackPreferenceOption<T>> options,
    required T selectedValue,
  }) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (sheetContext) => PlaybackPreferencesSheet<T>(
        title: title,
        options: options,
        selectedValue: selectedValue,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(title, style: theme.textTheme.titleLarge),
          ),
          RadioGroup<T>(
            groupValue: selectedValue,
            onChanged: (value) {
              if (value != null) {
                Navigator.of(context).pop(value);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in options)
                  RadioListTile<T>(
                    title: Text(option.label),
                    subtitle: option.subtitle != null
                        ? Text(option.subtitle!)
                        : null,
                    value: option.value,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Grouped settings card for playback behaviour and Mikan/source preferences.
class PlaybackPreferencesSection extends ConsumerStatefulWidget {
  const PlaybackPreferencesSection({super.key});

  @override
  ConsumerState<PlaybackPreferencesSection> createState() =>
      _PlaybackPreferencesSectionState();
}

class _PlaybackPreferencesSectionState
    extends ConsumerState<PlaybackPreferencesSection> {
  Future<void> _selectDefaultSpeed(PlaybackPreferencesStorage storage) async {
    final chosen = await PlaybackPreferencesSheet.show<double>(
      context,
      title: '默认播放倍速',
      options: kPlaybackSpeedOptions,
      selectedValue: storage.defaultSpeed,
    );
    if (chosen == null) return;
    await storage.setDefaultSpeed(chosen);
    try {
      await ref
          .read(playbackSpeedControllerProvider.notifier)
          .setPlaybackSpeed(chosen);
    } catch (_) {
      // SettingsStorage may not be overridden in isolated widget tests;
      // PlaybackPreferencesStorage remains authoritative.
    }
    if (mounted) setState(() {});
  }

  Future<void> _selectResolution(PlaybackPreferencesStorage storage) async {
    final chosen = await PlaybackPreferencesSheet.show<String>(
      context,
      title: '首选清晰度',
      options: kPreferredResolutionOptions,
      selectedValue: storage.preferredResolution,
    );
    if (chosen == null) return;
    await storage.setPreferredResolution(chosen);
    if (mounted) setState(() {});
  }

  Future<void> _selectSubtitleLang(PlaybackPreferencesStorage storage) async {
    final chosen = await PlaybackPreferencesSheet.show<String>(
      context,
      title: '首选字幕语言',
      options: kPreferredSubtitleLangOptions,
      selectedValue: storage.preferredSubtitleLang,
    );
    if (chosen == null) return;
    await storage.setPreferredSubtitleLang(chosen);
    if (mounted) setState(() {});
  }

  Future<void> _selectCodec(PlaybackPreferencesStorage storage) async {
    final chosen = await PlaybackPreferencesSheet.show<String>(
      context,
      title: '首选编码',
      options: kPreferredCodecOptions,
      selectedValue: storage.preferredCodec,
    );
    if (chosen == null) return;
    await storage.setPreferredCodec(chosen);
    if (mounted) setState(() {});
  }

  Future<void> _selectAnime4kPreset(PlaybackPreferencesStorage storage) async {
    final chosen = await PlaybackPreferencesSheet.show<Anime4kPreset>(
      context,
      title: 'Anime4K 实时超分默认档位',
      options: kAnime4kPresetOptions,
      selectedValue: storage.getAnime4kPreset(),
    );
    if (chosen == null) return;
    await storage.setAnime4kPreset(chosen);
    if (mounted) setState(() {});
  }

  Future<void> _resetSubtitleStyle(PlaybackPreferencesStorage storage) async {
    await storage.setSubtitleStyle(SubtitleStylePreferences.defaults);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('已恢复默认字幕样式')));
  }

  @override
  Widget build(BuildContext context) {
    final storage = ref.watch(playbackPreferencesStorageProvider).value;

    final speedLabel = formatPlaybackSpeedLabel(storage?.defaultSpeed ?? 1.0);
    final autoPlayNext = storage?.autoPlayNext ?? true;
    final autoSkipOp = storage?.autoSkipOp ?? false;
    final autoSkipEd = storage?.autoSkipEd ?? false;
    final autoMarkWatched = storage?.autoMarkWatched ?? true;
    final resolutionLabel = formatPreferredResolutionLabel(
      storage?.preferredResolution ?? '1080p',
    );
    final subtitleLangLabel = formatPreferredSubtitleLangLabel(
      storage?.preferredSubtitleLang ?? 'any',
    );
    final codecLabel = formatPreferredCodecLabel(
      storage?.preferredCodec ?? 'any',
    );
    final anime4kPreset = storage?.getAnime4kPreset() ?? Anime4kPreset.off;
    final subtitleStyle =
        storage?.getSubtitleStyle() ?? SubtitleStylePreferences.defaults;

    return SettingsSplitGroup(
      title: '播放与片源偏好',
      children: [
        ListTile(
          title: const Text('默认播放倍速'),
          subtitle: Text(speedLabel),
          trailing: const Icon(Icons.chevron_right),
          onTap: storage != null ? () => _selectDefaultSpeed(storage) : null,
        ),
        SwitchListTile(
          title: const Text('自动连播下一集'),
          subtitle: const Text('当前剧集播放结束后自动切换下一集'),
          value: autoPlayNext,
          onChanged: storage != null
              ? (enabled) async {
                  await storage.setAutoPlayNext(enabled);
                  if (mounted) setState(() {});
                }
              : null,
        ),
        SwitchListTile(
          key: const Key('settings-auto-skip-op'),
          title: const Text('自动跳过片头 (OP)'),
          subtitle: const Text('识别到片头区间时自动跳过（关闭时显示浮动跳过按钮）'),
          value: autoSkipOp,
          onChanged: storage != null
              ? (enabled) async {
                  await storage.setAutoSkipOp(enabled);
                  if (mounted) setState(() {});
                }
              : null,
        ),
        SwitchListTile(
          key: const Key('settings-auto-skip-ed'),
          title: const Text('自动跳过片尾 (ED)'),
          subtitle: const Text('自动跳过片尾并智能保留片尾彩蛋（C-Part）'),
          value: autoSkipEd,
          onChanged: storage != null
              ? (enabled) async {
                  await storage.setAutoSkipEd(enabled);
                  if (mounted) setState(() {});
                }
              : null,
        ),
        SwitchListTile(
          title: const Text('自动同步 Bangumi 看过状态'),
          subtitle: const Text('播放进度达 85% 时自动标记单集为看过'),
          value: autoMarkWatched,
          onChanged: storage != null
              ? (enabled) async {
                  await storage.setAutoMarkWatched(enabled);
                  if (mounted) setState(() {});
                }
              : null,
        ),
        ListTile(
          title: const Text('首选清晰度'),
          subtitle: Text(resolutionLabel),
          trailing: const Icon(Icons.chevron_right),
          onTap: storage != null ? () => _selectResolution(storage) : null,
        ),
        ListTile(
          title: const Text('首选字幕语言'),
          subtitle: Text(subtitleLangLabel),
          trailing: const Icon(Icons.chevron_right),
          onTap: storage != null ? () => _selectSubtitleLang(storage) : null,
        ),
        ListTile(
          title: const Text('首选编码'),
          subtitle: Text(codecLabel),
          trailing: const Icon(Icons.chevron_right),
          onTap: storage != null ? () => _selectCodec(storage) : null,
        ),
        ListTile(
          key: const Key('settings-anime4k-tile'),
          title: const Text('Anime4K 实时超分默认档位'),
          subtitle: Text(anime4kPreset.label),
          trailing: const Icon(Icons.chevron_right),
          onTap: storage != null ? () => _selectAnime4kPreset(storage) : null,
        ),
        ListTile(
          key: const Key('settings-subtitle-style-tile'),
          title: const Text('恢复默认字幕样式'),
          subtitle: Text(formatSubtitleStyleSummary(subtitleStyle)),
          trailing: const Icon(Icons.restore),
          onTap: storage != null ? () => _resetSubtitleStyle(storage) : null,
        ),
      ],
    );
  }
}
