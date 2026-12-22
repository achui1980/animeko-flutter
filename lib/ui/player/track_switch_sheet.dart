import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import '../../data/play/anime4k_shader_manager.dart';
import '../../data/settings/playback_preferences_storage.dart';

typedef SubtitleFilePicker = Future<XFile?> Function();

Future<XFile?> defaultSubtitleFilePicker() {
  final typeGroup = Platform.isIOS
      ? const XTypeGroup(
          label: 'Subtitles',
          extensions: ['ass', 'ssa', 'srt', 'vtt'],
          uniformTypeIdentifiers: ['public.data'],
        )
      : const XTypeGroup(
          label: 'Subtitles',
          extensions: ['ass', 'ssa', 'srt', 'vtt'],
        );
  return openFile(acceptedTypeGroups: [typeGroup]);
}

/// Bottom sheet for switching embedded/external subtitle tracks, adjusting
/// subtitle sync (`sub-delay`), customizing subtitle appearance, toggling
/// Anime4K upscaling presets, and switching audio tracks.
class TrackSwitchSheet extends StatefulWidget {
  const TrackSwitchSheet({
    super.key,
    required this.player,
    this.initialSubDelay = 0.0,
    this.onSubDelayChanged,
    this.pickSubtitleFile,
    this.subtitleStyle,
    this.onSubtitleStyleChanged,
    this.anime4kPreset,
    this.onAnime4kPresetChanged,
  });

  final Player player;
  final double initialSubDelay;
  final ValueChanged<double>? onSubDelayChanged;
  final SubtitleFilePicker? pickSubtitleFile;
  final SubtitleStylePreferences? subtitleStyle;
  final ValueChanged<SubtitleStylePreferences>? onSubtitleStyleChanged;
  final Anime4kPreset? anime4kPreset;
  final ValueChanged<Anime4kPreset>? onAnime4kPresetChanged;

  @override
  State<TrackSwitchSheet> createState() => _TrackSwitchSheetState();
}

class _TrackSwitchSheetState extends State<TrackSwitchSheet> {
  static const List<({String label, int argb, String keyHex})> _colorPresets = [
    (
      label: '白',
      argb: SubtitleStylePreferences.whiteArgb,
      keyHex: '0xFFFFFFFF',
    ),
    (
      label: '暖黄',
      argb: SubtitleStylePreferences.warmYellowArgb,
      keyHex: '0xFFFFE066',
    ),
    (
      label: '青蓝',
      argb: SubtitleStylePreferences.softCyanArgb,
      keyHex: '0xFF80E5FF',
    ),
    (
      label: '浅绿',
      argb: SubtitleStylePreferences.paleGreenArgb,
      keyHex: '0xFFB2F2BB',
    ),
  ];

  late Tracks _tracks = widget.player.state.tracks;
  late Track _activeTrack = widget.player.state.track;
  late double _subDelay = widget.initialSubDelay;
  late SubtitleStylePreferences? _subtitleStyle = widget.subtitleStyle;
  late Anime4kPreset? _anime4kPreset = widget.anime4kPreset;

  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<Track>? _trackSub;

  @override
  void initState() {
    super.initState();
    _tracksSub = widget.player.stream.tracks.listen((tracks) {
      if (mounted) setState(() => _tracks = tracks);
    });
    _trackSub = widget.player.stream.track.listen((track) {
      if (mounted) setState(() => _activeTrack = track);
    });
  }

  @override
  void didUpdateWidget(covariant TrackSwitchSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.subtitleStyle != oldWidget.subtitleStyle) {
      _subtitleStyle = widget.subtitleStyle;
    }
    if (widget.anime4kPreset != oldWidget.anime4kPreset) {
      _anime4kPreset = widget.anime4kPreset;
    }
  }

  @override
  void dispose() {
    unawaited(_tracksSub?.cancel());
    unawaited(_trackSub?.cancel());
    super.dispose();
  }

  static String _subtitleLabel(SubtitleTrack track) {
    final title = track.title?.trim();
    if (title != null && title.isNotEmpty) return title;
    final language = track.language?.trim();
    if (language != null && language.isNotEmpty) return language;
    return track.id;
  }

  static String? _subtitleMeta(SubtitleTrack track) {
    final title = track.title?.trim();
    final language = track.language?.trim();
    if (title != null &&
        title.isNotEmpty &&
        language != null &&
        language.isNotEmpty &&
        language != title) {
      return language;
    }
    if (track.uri) return '外挂字幕';
    return null;
  }

  static String _audioLabel(AudioTrack track) {
    final title = track.title?.trim();
    if (title != null && title.isNotEmpty) return title;
    final language = track.language?.trim();
    if (language != null && language.isNotEmpty) return language;
    return track.id;
  }

  static String? _audioMeta(AudioTrack track) {
    final title = track.title?.trim();
    final language = track.language?.trim();
    if (title != null &&
        title.isNotEmpty &&
        language != null &&
        language.isNotEmpty &&
        language != title) {
      return language;
    }
    return null;
  }

  List<SubtitleTrack> _selectableSubtitles() {
    final list = _tracks.subtitle
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final active = _activeTrack.subtitle;
    if (active.id != 'auto' &&
        active.id != 'no' &&
        !list.any((t) => t.id == active.id)) {
      list.add(active);
    }
    return list;
  }

  List<AudioTrack> _selectableAudios() {
    final list = _tracks.audio
        .where((t) => t.id != 'auto' && t.id != 'no')
        .toList();
    final active = _activeTrack.audio;
    if (active.id != 'auto' &&
        active.id != 'no' &&
        !list.any((t) => t.id == active.id)) {
      list.add(active);
    }
    return list;
  }

  Future<void> _loadExternalSubtitle() async {
    final picker = widget.pickSubtitleFile ?? defaultSubtitleFilePicker;
    final XFile? file = await picker();
    if (file == null || file.path.isEmpty) return;
    final track = SubtitleTrack.uri(file.path, title: p.basename(file.path));
    await widget.player.setSubtitleTrack(track);
  }

  Future<void> _setMpvPropertySafe(String key, String value) async {
    try {
      await (widget.player.platform as dynamic).setProperty(key, value);
    } catch (_) {
      // Safe no-op on mock/non-native PlatformPlayer implementations.
    }
  }

  Future<void> _applySubDelay(double rawSeconds) async {
    final normalized = (rawSeconds * 10).round() / 10.0;
    await _setMpvPropertySafe('sub-delay', normalized.toStringAsFixed(1));
    if (mounted) {
      setState(() => _subDelay = normalized);
    }
    widget.onSubDelayChanged?.call(normalized);
  }

  Future<void> _updateSubtitleStyle(SubtitleStylePreferences next) async {
    if (mounted) {
      setState(() => _subtitleStyle = next);
    }
    widget.onSubtitleStyleChanged?.call(next);
    await Anime4kShaderManager.applySubtitleStyle(next, _setMpvPropertySafe);
  }

  void _updateAnime4kPreset(Anime4kPreset next) {
    if (mounted) {
      setState(() => _anime4kPreset = next);
    }
    widget.onAnime4kPresetChanged?.call(next);
  }

  String _formatDelay(double seconds) {
    if (seconds == 0.0) return '0.0s';
    final sign = seconds > 0 ? '+' : '';
    return '$sign${seconds.toStringAsFixed(1)}s';
  }

  Widget _buildSliderRow({
    required ThemeData theme,
    required String label,
    required String valueLabel,
    required Key sliderKey,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
              Text(valueLabel, style: theme.textTheme.bodySmall),
            ],
          ),
          Slider(
            key: sliderKey,
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildSubtitleStyleSection(
    ThemeData theme,
    SubtitleStylePreferences style,
  ) {
    return Column(
      key: const Key('subtitle-style-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '字幕样式',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                key: const Key('subtitle-style-reset-button'),
                onPressed: () =>
                    _updateSubtitleStyle(SubtitleStylePreferences.defaults),
                child: const Text('恢复默认'),
              ),
            ],
          ),
        ),
        _buildSliderRow(
          theme: theme,
          label: '字号大小',
          valueLabel: '${style.fontSize}',
          sliderKey: const Key('subtitle-font-size-slider'),
          value: style.fontSize.toDouble(),
          min: SubtitleStylePreferences.minFontSize.toDouble(),
          max: SubtitleStylePreferences.maxFontSize.toDouble(),
          divisions:
              SubtitleStylePreferences.maxFontSize -
              SubtitleStylePreferences.minFontSize,
          onChanged: (v) =>
              _updateSubtitleStyle(style.copyWith(fontSize: v.round())),
        ),
        _buildSliderRow(
          theme: theme,
          label: '垂直位置',
          valueLabel: '${style.verticalPosition}%',
          sliderKey: const Key('subtitle-pos-slider'),
          value: style.verticalPosition.toDouble(),
          min: SubtitleStylePreferences.minVerticalPosition.toDouble(),
          max: SubtitleStylePreferences.maxVerticalPosition.toDouble(),
          divisions:
              SubtitleStylePreferences.maxVerticalPosition -
              SubtitleStylePreferences.minVerticalPosition,
          onChanged: (v) =>
              _updateSubtitleStyle(style.copyWith(verticalPosition: v.round())),
        ),
        _buildSliderRow(
          theme: theme,
          label: '描边粗细',
          valueLabel: style.borderSize.toStringAsFixed(1),
          sliderKey: const Key('subtitle-border-slider'),
          value: style.borderSize,
          min: SubtitleStylePreferences.minBorderSize,
          max: SubtitleStylePreferences.maxBorderSize,
          divisions: 10,
          onChanged: (v) => _updateSubtitleStyle(
            style.copyWith(borderSize: (v * 10).round() / 10.0),
          ),
        ),
        _buildSliderRow(
          theme: theme,
          label: '背景暗盒不透明度',
          valueLabel: '${(style.backgroundOpacity * 100).round()}%',
          sliderKey: const Key('subtitle-bg-opacity-slider'),
          value: style.backgroundOpacity,
          min: SubtitleStylePreferences.minBackgroundOpacity,
          max: SubtitleStylePreferences.maxBackgroundOpacity,
          divisions: 17,
          onChanged: (v) => _updateSubtitleStyle(
            style.copyWith(backgroundOpacity: (v * 100).round() / 100.0),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('字体颜色', style: theme.textTheme.bodySmall),
              for (final swatch in _colorPresets)
                ChoiceChip(
                  key: Key('subtitle-color-${swatch.keyHex}'),
                  avatar: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Color(swatch.argb),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.black54),
                    ),
                  ),
                  label: Text(swatch.label),
                  selected: style.colorArgb == swatch.argb,
                  onSelected: (_) => _updateSubtitleStyle(
                    style.copyWith(colorArgb: swatch.argb),
                  ),
                ),
            ],
          ),
        ),
        SwitchListTile(
          key: const Key('subtitle-override-ass-switch'),
          dense: true,
          title: const Text('覆盖内封 ASS 特效字幕样式'),
          value: style.overrideAss,
          onChanged: (v) =>
              _updateSubtitleStyle(style.copyWith(overrideAss: v)),
        ),
      ],
    );
  }

  Widget _buildAnime4kSection(ThemeData theme, Anime4kPreset preset) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Anime4K 画质超分',
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<Anime4kPreset>(
              key: const Key('player-anime4k-selector'),
              showSelectedIcon: false,
              segments: [
                for (final option in Anime4kPreset.values)
                  ButtonSegment<Anime4kPreset>(
                    value: option,
                    label: Text(option.shortLabel),
                  ),
              ],
              selected: {preset},
              onSelectionChanged: (selection) {
                if (selection.isNotEmpty) {
                  _updateAnime4kPreset(selection.first);
                }
              },
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Text(
            preset.description,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitles = _selectableSubtitles();
    final audios = _selectableAudios();
    final activeSubId = _activeTrack.subtitle.id;
    final activeAudioId = _activeTrack.audio.id;
    final showSubtitleStyle =
        _subtitleStyle != null && widget.onSubtitleStyleChanged != null;
    final showAnime4k =
        _anime4kPreset != null && widget.onAnime4kPresetChanged != null;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                '字幕轨道',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.subtitles_off_outlined),
              title: const Text('关闭字幕'),
              selected: activeSubId == 'no',
              trailing: activeSubId == 'no' ? const Icon(Icons.check) : null,
              onTap: () => widget.player.setSubtitleTrack(SubtitleTrack.no()),
            ),
            for (final track in subtitles)
              ListTile(
                dense: true,
                leading: Icon(
                  track.uri
                      ? Icons.insert_drive_file_outlined
                      : Icons.subtitles_outlined,
                ),
                title: Text(_subtitleLabel(track)),
                subtitle: _subtitleMeta(track) != null
                    ? Text(_subtitleMeta(track)!)
                    : null,
                selected: activeSubId == track.id,
                trailing: activeSubId == track.id
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => widget.player.setSubtitleTrack(track),
              ),
            ListTile(
              dense: true,
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('加载外挂字幕...'),
              subtitle: const Text('支持 .ass / .ssa / .srt / .vtt'),
              onTap: _loadExternalSubtitle,
            ),
            const Divider(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '字幕时间轴微调',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '当前偏移: ${_formatDelay(_subDelay)}',
                    key: const Key('sub-delay-label'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    key: const Key('sub-delay-minus'),
                    onPressed: () => _applySubDelay(_subDelay - 0.5),
                    child: const Text('-0.5s'),
                  ),
                  OutlinedButton(
                    key: const Key('sub-delay-reset'),
                    onPressed: () => _applySubDelay(0.0),
                    child: const Text('重置(0.0s)'),
                  ),
                  OutlinedButton(
                    key: const Key('sub-delay-plus'),
                    onPressed: () => _applySubDelay(_subDelay + 0.5),
                    child: const Text('+0.5s'),
                  ),
                ],
              ),
            ),
            if (showSubtitleStyle)
              _buildSubtitleStyleSection(theme, _subtitleStyle!),
            if (showAnime4k) _buildAnime4kSection(theme, _anime4kPreset!),
            const Divider(height: 24),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                '音轨',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (audios.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  '暂无可选音轨',
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              )
            else
              for (final track in audios)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.audiotrack_outlined),
                  title: Text(_audioLabel(track)),
                  subtitle: _audioMeta(track) != null
                      ? Text(_audioMeta(track)!)
                      : null,
                  selected: activeAudioId == track.id,
                  trailing: activeAudioId == track.id
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => widget.player.setAudioTrack(track),
                ),
          ],
        ),
      ),
    );
  }
}
