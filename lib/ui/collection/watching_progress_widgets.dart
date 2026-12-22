import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/play/last_played_episode_storage.dart';
import '../../data/play/source_override_storage.dart';
import '../../data/play/watch_history_storage.dart';
import '../../domain/play/episode_source_matcher.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/subject/continue_watching_controller.dart';
import '../../domain/subject/watching_collection_progress_controller.dart';
import '../common/anime_cover_card.dart';
import '../common/cached_anime_image.dart';

Future<void> _quickResumeWatchingSubject({
  required BuildContext context,
  required WidgetRef ref,
  required int subjectId,
  required String subjectName,
  required WatchingSubjectProgress progress,
}) async {
  final targetEp = progress.nextEpisode;
  if (targetEp == null) return;

  String? preferredSourceId;
  try {
    final historyStorage = await ref.read(watchHistoryStorageProvider.future);
    final entries = await historyStorage.getAll();
    for (final entry in entries) {
      if (entry.subjectId == subjectId && entry.sourceId.isNotEmpty) {
        preferredSourceId = entry.sourceId;
        break;
      }
    }
  } catch (_) {
    preferredSourceId = null;
  }

  Map<String, int> sourceOffsets = const {};
  try {
    final overrideStorage = await ref.read(
      sourceOverrideStorageProvider.future,
    );
    sourceOffsets = overrideStorage.getAllOffsets(subjectId);
  } catch (_) {
    sourceOffsets = const {};
  }

  List<MergedEpisode> allMerged = const [];
  try {
    allMerged = await ref.read(
      subjectEpisodesControllerProvider(
        subjectId: subjectId,
        subjectName: subjectName,
      ).future,
    );
  } catch (_) {
    allMerged = const [];
  }

  final ordinalIndex = progress.mainEpisodes.indexWhere(
    (e) => e.episodeId == targetEp.episodeId,
  );
  final matches = ordinalIndex >= 0
      ? EpisodeSourceIndex.from(
          allMerged,
          sourceOffsets: sourceOffsets,
        ).matchesAt(ordinalIndex, episode: targetEp)
      : const <MergedEpisode>[];

  MergedEpisode? selectedMatch;
  if (matches.isNotEmpty) {
    if (preferredSourceId != null) {
      for (final candidate in matches) {
        if (candidate.sourceId == preferredSourceId) {
          selectedMatch = candidate;
          break;
        }
      }
    }
    selectedMatch ??= matches.first;
  }

  if (!context.mounted) return;

  if (selectedMatch != null) {
    try {
      final lastStorage = await ref.read(
        lastPlayedEpisodeStorageProvider.future,
      );
      await lastStorage.set(subjectId, targetEp.episodeId);
      ref.invalidate(continueWatchingProvider(subjectId: subjectId));
    } catch (_) {
      // Best-effort persistence: playback still proceeds if prefs fail.
    }
    if (!context.mounted) return;
    await context.push(
      '/subject/$subjectId/play?name=${Uri.encodeComponent(subjectName)}',
      extra: selectedMatch,
    );
  } else {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(const SnackBar(content: Text('未匹配到可直接播放的片源，已打开番剧详情')));
    await context.push('/subject/$subjectId');
  }

  if (context.mounted) {
    invalidateWatchingProgressCache(subjectId);
    ref.invalidate(watchingSubjectProgressProvider(subjectId));
  }
}

/// Prominent pill badge indicating unwatched aired episodes (e.g. `'未看 2 话'`).
class WatchingUnwatchedBadge extends StatelessWidget {
  const WatchingUnwatchedBadge({
    super.key,
    required this.label,
    this.compact = false,
  });

  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 9,
        vertical: compact ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        style:
            (compact ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)
                ?.copyWith(
                  color: colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
      ),
    );
  }
}

/// Rich horizontal card for the "在看" (`CollectionType.doing`) list view:
/// displays cover, title, linear progress bar, watched/total count, unwatched
/// episode pill badge, and 1-tap quick-resume button.
class WatchingCollectionListCard extends ConsumerStatefulWidget {
  const WatchingCollectionListCard({
    super.key,
    required this.subjectId,
    required this.imageUrl,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
  });

  static const double height = 152.0;

  final int subjectId;
  final String imageUrl;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  ConsumerState<WatchingCollectionListCard> createState() =>
      _WatchingCollectionListCardState();
}

class _WatchingCollectionListCardState
    extends ConsumerState<WatchingCollectionListCard> {
  bool _isResuming = false;

  Future<void> _onQuickResume(WatchingSubjectProgress progress) async {
    if (_isResuming) return;
    setState(() => _isResuming = true);
    try {
      await _quickResumeWatchingSubject(
        context: context,
        ref: ref,
        subjectId: widget.subjectId,
        subjectName: widget.title,
        progress: progress,
      );
    } finally {
      if (mounted) {
        setState(() => _isResuming = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final progressAsync = ref.watch(
      watchingSubjectProgressProvider(widget.subjectId),
    );
    final progress = progressAsync.asData?.value;

    return Material(
      color: colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: SizedBox(
          height: WatchingCollectionListCard.height,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: AspectRatio(
                    aspectRatio: AnimeCoverCard.coverAspectRatio,
                    child: CachedAnimeImage(
                      imageUrl: widget.imageUrl,
                      width:
                          (WatchingCollectionListCard.height - 16) *
                          AnimeCoverCard.coverAspectRatio,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              widget.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (progress != null &&
                              progress.unwatchedAiredCount > 0) ...[
                            const SizedBox(width: 8),
                            WatchingUnwatchedBadge(
                              key: Key('unwatched-badge-${widget.subjectId}'),
                              label: '未看 ${progress.unwatchedAiredCount} 话',
                            ),
                          ],
                        ],
                      ),
                      if (progress != null) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress.progressFraction,
                            minHeight: 6,
                            backgroundColor:
                                colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                progress.progressText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (progress.nextEpisodeLabel != null &&
                                widget.trailing == null) ...[
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                key: Key('quick-resume-${widget.subjectId}'),
                                onPressed: () => _onQuickResume(progress),
                                style: FilledButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: _isResuming
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                      ),
                                label: Text(progress.nextEpisodeLabel!),
                              ),
                            ],
                          ],
                        ),
                      ] else if (widget.subtitle != null &&
                          widget.subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 4),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Poster grid card wrapper for the "在看" (`CollectionType.doing`) grid view:
/// overlays top-right unwatched badge, bottom progress pill, and 1-tap play
/// icon button over [AnimeCoverCard].
class WatchingCollectionGridCard extends ConsumerStatefulWidget {
  const WatchingCollectionGridCard({
    super.key,
    required this.subjectId,
    required this.imageUrl,
    required this.title,
    this.subtitle,
    this.onTap,
    this.editTrailing,
  });

  final int subjectId;
  final String imageUrl;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? editTrailing;

  @override
  ConsumerState<WatchingCollectionGridCard> createState() =>
      _WatchingCollectionGridCardState();
}

class _WatchingCollectionGridCardState
    extends ConsumerState<WatchingCollectionGridCard> {
  bool _isResuming = false;

  Future<void> _onQuickResume(WatchingSubjectProgress progress) async {
    if (_isResuming) return;
    setState(() => _isResuming = true);
    try {
      await _quickResumeWatchingSubject(
        context: context,
        ref: ref,
        subjectId: widget.subjectId,
        subjectName: widget.title,
        progress: progress,
      );
    } finally {
      if (mounted) {
        setState(() => _isResuming = false);
      }
    }
  }

  String _gridProgressText(WatchingSubjectProgress progress) {
    if (progress.totalCount > 0) {
      return '${progress.watchedCount}/${progress.totalCount}';
    }
    if (progress.airedCount > 0) {
      return '${progress.watchedCount}/${progress.airedCount}';
    }
    return '${progress.watchedCount}话';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progressAsync = ref.watch(
      watchingSubjectProgressProvider(widget.subjectId),
    );
    final progress = progressAsync.asData?.value;

    return Stack(
      children: [
        Positioned.fill(
          child: AnimeCoverCard(
            imageUrl: widget.imageUrl,
            title: widget.title,
            subtitle: widget.subtitle,
            onTap: widget.onTap,
          ),
        ),
        if (progress != null)
          Positioned(
            top: 4,
            left: 4,
            right: 4,
            child: AspectRatio(
              aspectRatio: AnimeCoverCard.coverAspectRatio,
              child: Stack(
                children: [
                  if (progress.unwatchedAiredCount > 0)
                    Positioned(
                      top: 6,
                      right: widget.editTrailing == null ? 6 : null,
                      left: widget.editTrailing != null ? 6 : null,
                      child: IgnorePointer(
                        child: WatchingUnwatchedBadge(
                          key: Key('unwatched-badge-${widget.subjectId}'),
                          label: '未看 ${progress.unwatchedAiredCount}',
                          compact: true,
                        ),
                      ),
                    ),
                  Positioned(
                    left: 6,
                    right: 6,
                    bottom: 6,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        IgnorePointer(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _gridProgressText(progress),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        if (progress.nextEpisode != null &&
                            widget.editTrailing == null)
                          SizedBox(
                            width: 32,
                            height: 32,
                            child: IconButton.filledTonal(
                              key: Key('quick-resume-${widget.subjectId}'),
                              padding: EdgeInsets.zero,
                              iconSize: 18,
                              tooltip: progress.nextEpisodeLabel,
                              onPressed: () => _onQuickResume(progress),
                              icon: _isResuming
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.play_arrow_rounded),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.editTrailing != null)
          Positioned(top: 6, right: 6, child: widget.editTrailing!),
      ],
    );
  }
}
