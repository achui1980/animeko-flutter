import 'package:flutter/material.dart';

import '../../data/download/downloaded_episode_repository.dart';
import '../../data/download/downloaded_episodes_provider.dart';
import '../../domain/download/download_queue_controller.dart';

class DownloadListItem extends StatelessWidget {
  const DownloadListItem({
    required this.row,
    required this.queueItem,
    required this.onCancel,
    required this.onRetry,
    required this.onDelete,
    this.onPlay,
    this.onPause,
    this.onResume,
    super.key,
  });

  final DownloadedEpisodeSummary row;
  final DownloadQueueItem? queueItem;
  final VoidCallback onCancel;
  final VoidCallback onRetry;
  final Future<void> Function() onDelete;
  final VoidCallback? onPlay;
  final VoidCallback? onPause;
  final VoidCallback? onResume;

  @override
  Widget build(BuildContext context) {
    final status = queueItem?.status;
    final isDownloading =
        status == DownloadQueueStatus.queued ||
        status == DownloadQueueStatus.downloading ||
        (status == null &&
            (row.status == DownloadStatus.downloading.name ||
                row.status == DownloadStatus.queued.name));
    final isPaused =
        status == DownloadQueueStatus.paused ||
        (status == null && row.status == DownloadStatus.paused.name);
    final isStalled = queueItem?.isStalled ?? false;
    final isInterrupted =
        status == null && row.status == DownloadStatus.interrupted.name;
    final isFailed =
        status == DownloadQueueStatus.failed ||
        (status == null && row.status == DownloadStatus.failed.name);
    final isCompleted =
        !isDownloading &&
        !isInterrupted &&
        !isPaused &&
        !isFailed &&
        row.status == DownloadStatus.completed.name;

    return ListTile(
      onTap: isCompleted ? onPlay : null,
      title: Text(row.subjectName),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${row.sourceId} · ${row.episodeLabel}'),
          if (isStalled)
            const Text('已停滞，正在重试')
          else if (isDownloading)
            LinearProgressIndicator(value: queueItem?.progress),
          if (isInterrupted) const Text('已中断'),
          if (isPaused) ...[
            LinearProgressIndicator(value: queueItem?.progress),
            Text(
              queueItem?.progress == null
                  ? '已暂停'
                  : '已暂停 · ${(queueItem!.progress! * 100).round()}%',
            ),
          ],
          if (isFailed)
            Text(queueItem?.errorMessage ?? row.errorMessage ?? '下载失败'),
        ],
      ),
      isThreeLine: isDownloading || isFailed || isInterrupted || isPaused,
      trailing: isDownloading
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(onPressed: onPause, child: const Text('暂停')),
                TextButton(onPressed: onCancel, child: const Text('取消')),
              ],
            )
          : isPaused
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(onPressed: onResume, child: const Text('继续')),
                TextButton(onPressed: onCancel, child: const Text('取消')),
              ],
            )
          : (isFailed || isInterrupted)
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(onPressed: onRetry, child: const Text('重试')),
                TextButton(onPressed: onDelete, child: const Text('删除')),
              ],
            )
          : isCompleted
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  onPressed: onPlay,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('播放'),
                ),
                TextButton(onPressed: onDelete, child: const Text('删除')),
              ],
            )
          : TextButton(onPressed: onDelete, child: const Text('删除')),
    );
  }
}
