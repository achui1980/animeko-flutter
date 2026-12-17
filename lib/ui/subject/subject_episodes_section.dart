import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../domain/download/download_queue_controller.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/subject/subject_detail_controller.dart';
import '../../domain/subject/subject_episode_progress_controller.dart';
import '../../domain/subject/subject_main_episodes_controller.dart';
import '../common/error_retry_view.dart';
import '../download/download_badge_button.dart';
import '../download/download_panel.dart';
import 'episode_number_grid.dart';
import 'episode_playback_sheet.dart';
import 'subject_meta_text.dart';

/// 中栏的「选集」区块：标题行（左「选集」，右观看进度「已看 X / Y 集」及
/// 「连载至 NN · 预定全 NN 话」）+ `EpisodeNumberGrid`。
///
/// 标题右侧的进度文案和标题区 meta 行用的是同一个纯函数
/// [formatEpisodeProgress]，不重复实现。
class SubjectEpisodesSection extends ConsumerWidget {
  const SubjectEpisodesSection({
    super.key,
    required this.subjectId,
    required this.subjectName,
    this.now,
  });

  final int subjectId;
  final String subjectName;

  /// 仅测试用：固定「今天」，让「连载至 NN」可断言。
  final DateTime? now;

  Future<void> _runProgressUpdate(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('同步观看进度失败：$error')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final episodesAsync = ref.watch(
      subjectMainEpisodesControllerProvider(subjectId: subjectId),
    );
    final mergedEpisodesAsync = ref.watch(
      subjectEpisodesControllerProvider(
        subjectId: subjectId,
        subjectName: subjectName,
      ),
    );
    final episodeCount = ref
        .watch(subjectDetailControllerProvider(subjectId: subjectId))
        .value
        ?.episodeCount;
    final episodeStatuses =
        ref.watch(subjectEpisodeProgressControllerProvider(subjectId)).value ??
        const <int, EpisodeWatchStatus>{};

    return episodesAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      // 重试要作废「源」provider（详情接口），而不是这个派生 provider ——
      // 剧集数组是从详情响应里算出来的，作废派生的那个不会重新发请求。
      error: (error, _) => ErrorRetryView(
        message: '加载剧集列表失败：$error',
        onRetry: () => ref.invalidate(
          subjectDetailControllerProvider(subjectId: subjectId),
        ),
      ),
      data: (episodes) {
        if (episodes.isEmpty) return const SizedBox.shrink();
        final mainEpisodes = episodes.where((e) => e.isMain).toList();
        final progress = formatEpisodeProgress(
          episodes: mainEpisodes,
          episodeCount: episodeCount,
          now: now,
        );
        final watchedCount = episodes
            .where(
              (e) => episodeStatuses[e.episodeId] == EpisodeWatchStatus.watched,
            )
            .length;
        final orderedIds = episodes.map((e) => e.episodeId).toList();

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('选集', style: theme.textTheme.titleSmall),
                  if (watchedCount > 0) ...[
                    const SizedBox(width: 8),
                    Text(
                      '已看 $watchedCount / ${episodes.length} 集',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Consumer(
                    builder: (context, ref, _) {
                      final queue =
                          ref.watch(downloadQueueControllerProvider).value ??
                          const <String, DownloadQueueItem>{};
                      final activeCount = queue.keys
                          .where((key) => key.startsWith('$subjectId::'))
                          .length;
                      final state = activeCount > 0
                          ? DownloadButtonState.downloading
                          : DownloadButtonState.idle;
                      return DownloadBadgeButton(
                        downloadState: state,
                        activeCount: activeCount,
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => SizedBox(
                            height: MediaQuery.of(context).size.height * 0.8,
                            child: DownloadPanel(
                              subjectId: subjectId,
                              subjectName: subjectName,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  if (progress != null) const SizedBox(width: 8),
                  if (progress != null)
                    Text(
                      progress,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              EpisodeNumberGrid(
                episodes: episodes,
                mergedEpisodesAsync: mergedEpisodesAsync,
                episodeStatuses: episodeStatuses,
                onEpisodeStatusChange: (episode, status) => _runProgressUpdate(
                  context,
                  () => ref
                      .read(
                        subjectEpisodeProgressControllerProvider(
                          subjectId,
                        ).notifier,
                      )
                      .setEpisodeStatus(episode.episodeId, status),
                ),
                onMarkWatchedUpTo: (episode) => _runProgressUpdate(
                  context,
                  () => ref
                      .read(
                        subjectEpisodeProgressControllerProvider(
                          subjectId,
                        ).notifier,
                      )
                      .markWatchedUpTo(episode.episodeId, orderedIds),
                ),
                onEpisodeTap: (ordinalIndex, episode) =>
                    showModalBottomSheet<void>(
                      context: context,
                      builder: (_) => EpisodePlaybackSheet(
                        subjectId: subjectId,
                        subjectName: subjectName,
                        ordinalIndex: ordinalIndex,
                        episode: episode,
                      ),
                    ),
              ),
            ],
          ),
        );
      },
    );
  }
}
