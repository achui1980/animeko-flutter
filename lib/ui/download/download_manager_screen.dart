import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/download/downloaded_episodes_provider.dart';
import '../../domain/settings/download_concurrency_controller.dart';
import 'download_panel.dart';

/// Thin wrapper around [DownloadPanel] for the `/downloads` route (still
/// reachable from Settings -> "下载管理"). `subjectId: null` means this
/// covers every subject's downloads, with no episode-selection tab.
class DownloadManagerScreen extends ConsumerWidget {
  const DownloadManagerScreen({super.key, this.onPlay});

  final void Function(DownloadedEpisodeSummary item)? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final concurrency = ref.watch(downloadConcurrencyControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('下载管理'),
        actions: [
          const Text('同时下载'),
          const SizedBox(width: 8),
          DropdownButton<int>(
            key: const Key('download_concurrency_selector'),
            value: concurrency.value ?? 2,
            items: [
              for (final value in [1, 2, 3])
                DropdownMenuItem(value: value, child: Text('$value')),
            ],
            onChanged: (value) {
              if (value != null) {
                ref
                    .read(downloadConcurrencyControllerProvider.notifier)
                    .setMaxConcurrent(value);
              }
            },
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: DownloadPanel(
        subjectId: null,
        onPlay: onPlay ?? (item) => playDownloadedEpisode(context, item),
      ),
    );
  }
}
