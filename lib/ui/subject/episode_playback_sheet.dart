import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/play/last_played_episode_storage.dart';
import '../../data/play/source_override_storage.dart';
import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../data/subject/subject_episode_models.dart';
import '../../domain/media/media_registry.dart';
import '../../domain/media/media_source.dart';
import '../../domain/play/episode_source_matcher.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/subject/continue_watching_controller.dart';
import '../../domain/subject/subject_episode_progress_controller.dart';
import 'episode_source_sheet.dart' show sourceLabel;

String? _formatEpisodeDuration(String? raw) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final normalized = trimmed.startsWith('00:') && trimmed.length == 8
      ? trimmed.substring(3)
      : trimmed;
  return '⏱ $normalized';
}

/// Modal bottom sheet for exactly one episode's playback sources --
/// opened by tapping a number in `EpisodeNumberGrid`.
///
/// Unlike `EpisodeSourceSheet` (which lists every episode across every
/// source, and which nothing in `lib/` constructs any more -- only its own
/// test does; the grid it wrapped, `EpisodeSourceGrid`, is still live in
/// `lib/ui/player/player_screen.dart:726`), this always
/// shows exactly one episode's matched candidates (via
/// [matchEpisodeSources]), even when there's only one -- see the
/// design doc's Section 3 (Q8: interaction consistency, never
/// auto-skip straight to playback). Reads live from
/// `subjectEpisodesControllerProvider` so it auto-refreshes if the
/// background scraper fetch is still in flight when opened.
class EpisodePlaybackSheet extends ConsumerStatefulWidget {
  const EpisodePlaybackSheet({
    super.key,
    required this.subjectId,
    required this.subjectName,
    required this.ordinalIndex,
    required this.episode,
  });

  final int subjectId;
  final String subjectName;
  final int ordinalIndex;
  final SubjectEpisode episode;

  @override
  ConsumerState<EpisodePlaybackSheet> createState() =>
      _EpisodePlaybackSheetState();
}

class _EpisodePlaybackSheetState extends ConsumerState<EpisodePlaybackSheet> {
  bool _descriptionExpanded = false;

  @override
  void didUpdateWidget(covariant EpisodePlaybackSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episode.episodeId != widget.episode.episodeId) {
      _descriptionExpanded = false;
    }
  }

  void _openCalibrationDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => _SourceCalibrationDialog(
        subjectId: widget.subjectId,
        subjectName: widget.subjectName,
      ),
    );
  }

  Future<void> _toggleWatchStatus(bool isWatched) async {
    final nextStatus = isWatched
        ? EpisodeWatchStatus.unwatched
        : EpisodeWatchStatus.watched;
    try {
      await ref
          .read(
            subjectEpisodeProgressControllerProvider(widget.subjectId).notifier,
          )
          .setEpisodeStatus(widget.episode.episodeId, nextStatus);
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('更新单集观看状态失败，请稍后重试')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final subjectId = widget.subjectId;
    final subjectName = widget.subjectName;
    final ordinalIndex = widget.ordinalIndex;
    final episode = widget.episode;
    final theme = Theme.of(context);

    final mergedAsync = ref.watch(
      subjectEpisodesControllerProvider(
        subjectId: subjectId,
        subjectName: subjectName,
      ),
    );
    final sources = ref.watch(mediaSourcesProvider);
    ref.watch(sourceOverrideVersionProvider(subjectId));
    final overrideStorage = ref.watch(sourceOverrideStorageProvider).value;
    final sourceOffsets =
        overrideStorage?.getAllOffsets(subjectId) ?? const <String, int>{};

    final progressMap =
        ref.watch(subjectEpisodeProgressControllerProvider(subjectId)).value ??
        const <int, EpisodeWatchStatus>{};
    final isWatched =
        progressMap[episode.episodeId] == EpisodeWatchStatus.watched;

    final durationLabel = _formatEpisodeDuration(episode.duration);
    final rawDescription = episode.description?.trim();
    final description = (rawDescription != null && rawDescription.isNotEmpty)
        ? rawDescription
        : null;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    episode.displayName,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                if (isWatched)
                  FilledButton.tonalIcon(
                    key: const Key('episode_watch_toggle'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _toggleWatchStatus(true),
                    icon: const Icon(Icons.check_circle, size: 18),
                    label: const Text('已看'),
                  )
                else
                  TextButton.icon(
                    key: const Key('episode_watch_toggle'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () => _toggleWatchStatus(false),
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('标为看过'),
                  ),
                const SizedBox(width: 4),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _openCalibrationDialog(context),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('片源校准'),
                ),
              ],
            ),
            if (durationLabel != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  durationLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (description != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InkWell(
                  key: const Key('episode_description_toggle'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => setState(() {
                    _descriptionExpanded = !_descriptionExpanded;
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      description,
                      key: const Key('episode_description_text'),
                      maxLines: _descriptionExpanded ? null : 2,
                      overflow: _descriptionExpanded
                          ? null
                          : TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            mergedAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
              // Any failure to fetch/match the scraper-side episode
              // list (including MediaNotFoundException) is shown the
              // same as "no source matched" -- see the design doc's
              // Section 3.
              error: (error, stack) => const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('暂无播放源'),
              ),
              data: (merged) {
                final matches = matchEpisodeSources(
                  ordinalIndex: ordinalIndex,
                  allMerged: merged,
                  episode: episode,
                  sourceOffsets: sourceOffsets,
                );
                if (matches.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('暂无播放源'),
                  );
                }
                return Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final match in matches)
                          ListTile(
                            title: Text(sourceLabel(sources, match.sourceId)),
                            subtitle: match.title.isNotEmpty
                                ? Text(
                                    match.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            trailing: FilledButton(
                              onPressed: () async {
                                // Remember which Bangumi episode was opened so
                                // the detail page's 继续观看 button can point
                                // back at it. This is the ONLY place that still
                                // knows the Bangumi `episodeId` -- `PlayerScreen`
                                // only ever sees `MergedEpisode`.
                                final storage = await ref.read(
                                  lastPlayedEpisodeStorageProvider.future,
                                );
                                await storage.set(subjectId, episode.episodeId);
                                // `lastPlayedEpisodeStorageProvider` yields a
                                // mutable object, so nothing re-emits on write --
                                // invalidate the derived provider explicitly or
                                // the button keeps its old label.
                                ref.invalidate(
                                  continueWatchingProvider(
                                    subjectId: subjectId,
                                  ),
                                );
                                if (!context.mounted) return;
                                Navigator.of(context).pop();
                                context.push(
                                  '/subject/$subjectId/play'
                                  '?name=${Uri.encodeComponent(subjectName)}',
                                  extra: match,
                                );
                              },
                              child: const Text('播放'),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

String _formatOffset(int offset) =>
    offset > 0 ? '偏移: +$offset 集' : '偏移: $offset 集';

class _SourceCalibrationDialog extends ConsumerWidget {
  const _SourceCalibrationDialog({
    required this.subjectId,
    required this.subjectName,
  });

  final int subjectId;
  final String subjectName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(mediaSourcesProvider);
    ref.watch(sourceOverrideVersionProvider(subjectId));
    final overrideStorage = ref.watch(sourceOverrideStorageProvider).value;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 500),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.tune_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '片源校准',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (sources.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text('暂无可用片源')),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: sources.length,
                    separatorBuilder: (_, _) => const Divider(height: 20),
                    itemBuilder: (context, index) {
                      final source = sources[index];
                      return _SourceCalibrationSection(
                        key: ValueKey('calibration_${source.id}'),
                        subjectId: subjectId,
                        subjectName: subjectName,
                        source: source,
                        currentOffset:
                            overrideStorage?.getEpisodeOffset(
                              subjectId,
                              source.id,
                            ) ??
                            0,
                        currentBinding: overrideStorage?.getBinding(
                          subjectId,
                          source.id,
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceCalibrationSection extends ConsumerStatefulWidget {
  const _SourceCalibrationSection({
    super.key,
    required this.subjectId,
    required this.subjectName,
    required this.source,
    required this.currentOffset,
    required this.currentBinding,
  });

  final int subjectId;
  final String subjectName;
  final MediaSource source;
  final int currentOffset;
  final SourceManualBinding? currentBinding;

  @override
  ConsumerState<_SourceCalibrationSection> createState() =>
      _SourceCalibrationSectionState();
}

class _SourceCalibrationSectionState
    extends ConsumerState<_SourceCalibrationSection> {
  late final TextEditingController _queryController;
  List<MediaCandidate> _candidates = const [];
  bool _isSearching = false;
  bool _hasSearched = false;
  Object? _searchError;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(
      text: widget.currentBinding?.customQuery ?? widget.subjectName,
    );
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  SubjectEpisodesController get _controller => ref.read(
    subjectEpisodesControllerProvider(
      subjectId: widget.subjectId,
      subjectName: widget.subjectName,
    ).notifier,
  );

  Future<void> _setOffset(int nextOffset) async {
    await _controller.setEpisodeOffset(widget.source.id, nextOffset);
  }

  Future<void> _runSearch() async {
    final query = _queryController.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _isSearching = true;
      _searchError = null;
    });
    try {
      final results = await _controller.searchSource(widget.source, query);
      if (!mounted) return;
      setState(() {
        _candidates = results;
        _hasSearched = true;
        _isSearching = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _candidates = const [];
        _hasSearched = true;
        _searchError = error;
        _isSearching = false;
      });
    }
  }

  Future<void> _bindCandidate(MediaCandidate candidate) async {
    await _controller.bindCandidate(
      sourceId: widget.source.id,
      candidate: candidate,
      customQuery: _queryController.text,
    );
  }

  Future<void> _clearBinding() async {
    await _controller.clearManualBinding(widget.source.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final binding = widget.currentBinding;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.source.displayName,
                style: theme.textTheme.titleSmall,
              ),
            ),
            if (binding != null)
              TextButton(
                key: ValueKey('reset_binding_${widget.source.id}'),
                onPressed: _clearBinding,
                child: const Text('恢复自动匹配'),
              ),
          ],
        ),
        if (binding != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '已手动绑定: ${binding.candidateTitle}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _formatOffset(widget.currentOffset),
              style: theme.textTheme.bodyMedium,
            ),
            OutlinedButton(
              key: ValueKey('offset_dec_${widget.source.id}'),
              onPressed: () => _setOffset(widget.currentOffset - 1),
              child: const Text('-1'),
            ),
            TextButton(
              key: ValueKey('offset_reset_${widget.source.id}'),
              onPressed: () => _setOffset(0),
              child: const Text('重置(0)'),
            ),
            OutlinedButton(
              key: ValueKey('offset_inc_${widget.source.id}'),
              onPressed: () => _setOffset(widget.currentOffset + 1),
              child: const Text('+1'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: ValueKey('search_input_${widget.source.id}'),
                controller: _queryController,
                decoration: const InputDecoration(
                  hintText: '输入关键词搜索片源',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _runSearch(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              key: ValueKey('search_btn_${widget.source.id}'),
              onPressed: _isSearching ? null : _runSearch,
              child: const Text('搜索'),
            ),
          ],
        ),
        if (_isSearching)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(),
          )
        else if (_searchError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '搜索失败',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          )
        else if (_hasSearched && _candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('未找到匹配候选', style: theme.textTheme.bodySmall),
          )
        else if (_candidates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final candidate in _candidates)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text(candidate.title),
                    trailing:
                        binding?.candidateId == mediaCandidateId(candidate)
                        ? Icon(
                            Icons.check_circle,
                            size: 18,
                            color: theme.colorScheme.primary,
                          )
                        : null,
                    onTap: () => _bindCandidate(candidate),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
