import 'dart:async';
import 'dart:io' show Platform;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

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
/// subtitle sync (`sub-delay`), and switching audio tracks.
class TrackSwitchSheet extends StatefulWidget {
  const TrackSwitchSheet({
    super.key,
    required this.player,
    this.initialSubDelay = 0.0,
    this.onSubDelayChanged,
    this.pickSubtitleFile,
  });

  final Player player;
  final double initialSubDelay;
  final ValueChanged<double>? onSubDelayChanged;
  final SubtitleFilePicker? pickSubtitleFile;

  @override
  State<TrackSwitchSheet> createState() => _TrackSwitchSheetState();
}

class _TrackSwitchSheetState extends State<TrackSwitchSheet> {
  late Tracks _tracks = widget.player.state.tracks;
  late Track _activeTrack = widget.player.state.track;
  late double _subDelay = widget.initialSubDelay;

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

  Future<void> _applySubDelay(double rawSeconds) async {
    final normalized = (rawSeconds * 10).round() / 10.0;
    try {
      await (widget.player.platform as dynamic).setProperty(
        'sub-delay',
        normalized.toStringAsFixed(1),
      );
    } catch (_) {
      // Safe no-op on mock/non-native PlatformPlayer implementations.
    }
    if (mounted) {
      setState(() => _subDelay = normalized);
    }
    widget.onSubDelayChanged?.call(normalized);
  }

  String _formatDelay(double seconds) {
    if (seconds == 0.0) return '0.0s';
    final sign = seconds > 0 ? '+' : '';
    return '$sign${seconds.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitles = _selectableSubtitles();
    final audios = _selectableAudios();
    final activeSubId = _activeTrack.subtitle.id;
    final activeAudioId = _activeTrack.audio.id;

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
