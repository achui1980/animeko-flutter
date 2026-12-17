import 'package:flutter/material.dart';

import '../../data/download/downloaded_episodes_provider.dart';
import 'download_panel.dart';

/// Thin wrapper around [DownloadPanel] for the `/downloads` route (still
/// reachable from Settings -> "下载管理"). `subjectId: null` means this
/// covers every subject's downloads, with no episode-selection tab.
class DownloadManagerScreen extends StatelessWidget {
  const DownloadManagerScreen({super.key, this.onPlay});

  final void Function(DownloadedEpisodeSummary item)? onPlay;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('下载管理')),
      body: DownloadPanel(
        subjectId: null,
        onPlay: onPlay ?? (item) => playDownloadedEpisode(context, item),
      ),
    );
  }
}
