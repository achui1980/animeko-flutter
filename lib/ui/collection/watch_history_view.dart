import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/play/last_played_episode_storage.dart';
import '../../data/play/watch_history_storage.dart';
import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../domain/play/subject_episodes_controller.dart';
import '../../domain/play/watch_history_cover_backfiller.dart';
import '../../domain/subject/continue_watching_controller.dart';
import '../../domain/subject_card.dart';
import '../common/cached_anime_image.dart';
import '../common/empty_view.dart';
import '../common/error_retry_view.dart';
import '../subject/subject_navigation.dart';

/// Displays locally persisted watch history ([WatchHistoryStorage]) with
/// one-tap resume playback, jump to subject detail, single-item removal,
/// and clear-all confirmation.
class WatchHistoryView extends ConsumerStatefulWidget {
  const WatchHistoryView({super.key, this.filterQuery = ''});

  final String filterQuery;

  @override
  ConsumerState<WatchHistoryView> createState() => _WatchHistoryViewState();
}

class _WatchHistoryViewState extends ConsumerState<WatchHistoryView> {
  List<WatchHistoryEntry>? _entries;
  Object? _loadError;
  WatchHistoryStorage? _loadedStorage;
  final Set<int> _resumingSubjectIds = <int>{};
  final Set<int> _attemptedCoverIds = <int>{};

  Future<void> _reload(WatchHistoryStorage storage) async {
    try {
      final list = await storage.getAll();
      if (!mounted) return;
      setState(() {
        _loadedStorage = storage;
        _entries = list;
        _loadError = null;
      });
      if (list.isEmpty) return;
      final updated = await backfillWatchHistoryCovers(
        storage: storage,
        entries: list,
        fetchRemoteCover: (id) => ref
            .read(bangumiEpisodeCollectionApiProvider)
            .getSubjectCoverUrl(id),
        isAlive: () => mounted,
        attemptedSubjectIds: _attemptedCoverIds,
      );
      if (updated && mounted) {
        final refreshed = await storage.getAll();
        if (!mounted) return;
        setState(() {
          _entries = refreshed;
        });
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loadedStorage = storage;
        _loadError = error;
      });
    }
  }

  Future<void> _removeEntry(WatchHistoryStorage storage, int subjectId) async {
    await storage.remove(subjectId);
    await _reload(storage);
  }

  Future<void> _confirmAndClear(WatchHistoryStorage storage) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清空观看历史'),
        content: const Text('确定要清空全部观看历史记录吗？此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await storage.clear();
    await _reload(storage);
  }

  void _openDetail(WatchHistoryEntry entry) {
    openSubjectDetail(
      context,
      SubjectCard(
        id: entry.subjectId,
        name: entry.subjectName,
        nameCn: entry.subjectName,
        imageUrl: entry.imageUrl,
      ),
    );
  }

  Future<void> _continuePlay(WatchHistoryEntry entry) async {
    if (_resumingSubjectIds.contains(entry.subjectId)) return;
    setState(() => _resumingSubjectIds.add(entry.subjectId));
    try {
      if (entry.bangumiEpisodeId != null) {
        try {
          final lastPlayed = await ref.read(
            lastPlayedEpisodeStorageProvider.future,
          );
          await lastPlayed.set(entry.subjectId, entry.bangumiEpisodeId!);
          ref.invalidate(continueWatchingProvider(subjectId: entry.subjectId));
        } catch (_) {
          // Best-effort sync of last played episode pointer.
        }
      }

      MergedEpisode? matched;
      try {
        final episodes = await ref.read(
          subjectEpisodesControllerProvider(
            subjectId: entry.subjectId,
            subjectName: entry.subjectName,
          ).future,
        );
        for (final candidate in episodes) {
          if (candidate.sourceId == entry.sourceId &&
              candidate.title == entry.episodeTitle) {
            matched = candidate;
            break;
          }
        }
        if (matched == null) {
          for (final candidate in episodes) {
            if (candidate.title == entry.episodeTitle) {
              matched = candidate;
              break;
            }
          }
        }
      } catch (_) {
        matched = null;
      }

      if (!mounted) return;
      if (matched != null) {
        context.push(
          '/subject/${entry.subjectId}/play'
          '?name=${Uri.encodeComponent(entry.subjectName)}',
          extra: matched,
        );
      } else {
        _openDetail(entry);
      }
    } finally {
      if (mounted) {
        setState(() => _resumingSubjectIds.remove(entry.subjectId));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final storageAsync = ref.watch(watchHistoryStorageProvider);
    return storageAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => ErrorRetryView(
        message: '加载观看历史失败：$error',
        onRetry: () => ref.invalidate(watchHistoryStorageProvider),
      ),
      data: (storage) {
        if (!identical(_loadedStorage, storage)) {
          _loadedStorage = storage;
          _reload(storage);
        }
        if (_loadError != null) {
          return ErrorRetryView(
            message: '读取观看历史失败：$_loadError',
            onRetry: () => _reload(storage),
          );
        }
        final entries = _entries;
        if (entries == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (entries.isEmpty) {
          return const EmptyView(message: '暂无观看记录');
        }

        final query = widget.filterQuery.trim().toLowerCase();
        final filtered = query.isEmpty
            ? entries
            : entries
                  .where(
                    (e) =>
                        e.subjectName.toLowerCase().contains(query) ||
                        e.episodeTitle.toLowerCase().contains(query),
                  )
                  .toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                children: [
                  Text(
                    '共 ${filtered.length} 条记录',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => _confirmAndClear(storage),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                    label: const Text('清空历史'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const EmptyView(message: '未找到匹配的观看记录')
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final entry = filtered[index];
                        final isResuming = _resumingSubjectIds.contains(
                          entry.subjectId,
                        );
                        return _WatchHistoryCard(
                          entry: entry,
                          isResuming: isResuming,
                          onOpenDetail: () => _openDetail(entry),
                          onContinuePlay: () => _continuePlay(entry),
                          onRemove: () =>
                              _removeEntry(storage, entry.subjectId),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _WatchHistoryCard extends StatelessWidget {
  const _WatchHistoryCard({
    required this.entry,
    required this.isResuming,
    required this.onOpenDetail,
    required this.onContinuePlay,
    required this.onRemove,
  });

  final WatchHistoryEntry entry;
  final bool isResuming;
  final VoidCallback onOpenDetail;
  final VoidCallback onContinuePlay;
  final VoidCallback onRemove;

  static String _formatRelativeTime(int updatedAtMillis) {
    if (updatedAtMillis <= 0) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(updatedAtMillis),
    );
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    return '${(diff.inDays / 30).floor()} 个月前';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasDuration = entry.durationMs > 0;
    final progress = hasDuration
        ? (entry.positionMs / entry.durationMs).clamp(0.0, 1.0)
        : 0.0;
    final percent = (progress * 100).round();
    final progressText = hasDuration
        ? '看到 ${entry.episodeTitle} · $percent%'
        : '看到 ${entry.episodeTitle}';
    final timeText = _formatRelativeTime(entry.updatedAtMillis);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpenDetail,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CachedAnimeImage(
                    imageUrl: entry.imageUrl ?? '',
                    width: 68,
                    height: 96,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.subjectName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        progressText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (hasDuration) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 4,
                          ),
                        ),
                      ],
                      if (timeText.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          timeText,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.outline,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: isResuming ? null : onContinuePlay,
                  icon: isResuming
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('继续播放'),
                ),
                IconButton(
                  key: ValueKey('delete_history_${entry.subjectId}'),
                  tooltip: '移除记录',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
