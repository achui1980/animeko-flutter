import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/subject/bangumi_episode_collection_api.dart';
import '../../data/subject/subject_episode_models.dart';
import '../../domain/play/episode_source_matcher.dart';
import '../../domain/play/subject_episodes_controller.dart';
import 'subject_meta_text.dart' show formatEpisodeNumber;

/// Compact grid of episode-number buttons (01/02/03/...). Tapping a number
/// opens a per-episode source-selection sheet (see `EpisodePlaybackSheet`);
/// long-pressing or right-clicking opens a quick Bangumi watch-status menu.
///
/// Renders no section header and no page-level padding of its own: the
/// enclosing `SubjectEpisodesSection` owns the 「选集」 header row and the
/// page's left/right gutter comes from `pagePadding`.
class EpisodeNumberGrid extends StatefulWidget {
  const EpisodeNumberGrid({
    super.key,
    required this.episodes,
    required this.mergedEpisodesAsync,
    required this.onEpisodeTap,
    this.episodeStatuses = const {},
    this.onEpisodeStatusChange,
    this.onMarkWatchedUpTo,
  });

  /// Number of episode buttons rendered at once. Also the range-chip width.
  static const int chunkSize = 100;

  final List<SubjectEpisode> episodes;
  final AsyncValue<List<MergedEpisode>> mergedEpisodesAsync;

  /// [ordinalIndex] is the episode's position in the *full* [episodes] list,
  /// not within the visible chunk -- playback source matching depends on it.
  final void Function(int ordinalIndex, SubjectEpisode episode) onEpisodeTap;

  /// Per-episode Bangumi watch statuses keyed by `SubjectEpisode.episodeId`.
  final Map<int, EpisodeWatchStatus> episodeStatuses;

  /// Invoked when the user picks a single-episode status from the quick menu.
  final void Function(SubjectEpisode episode, EpisodeWatchStatus status)?
  onEpisodeStatusChange;

  /// Invoked when the user picks 「看到本集（含之前集数）」 from the quick menu.
  final void Function(SubjectEpisode episode)? onMarkWatchedUpTo;

  @override
  State<EpisodeNumberGrid> createState() => _EpisodeNumberGridState();
}

class _EpisodeNumberGridState extends State<EpisodeNumberGrid> {
  int _chunkIndex = 0;

  int get _chunkCount =>
      (widget.episodes.length / EpisodeNumberGrid.chunkSize).ceil();

  @override
  Widget build(BuildContext context) {
    final merged = widget.mergedEpisodesAsync.value;
    final isStillLoading =
        merged == null && widget.mergedEpisodesAsync.isLoading;
    final sourceIndex = merged == null ? null : EpisodeSourceIndex.from(merged);

    final chunkIndex = _chunkCount == 0
        ? 0
        : math.min(_chunkIndex, _chunkCount - 1);
    final start = chunkIndex * EpisodeNumberGrid.chunkSize;
    final end = math.min(
      start + EpisodeNumberGrid.chunkSize,
      widget.episodes.length,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_chunkCount > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _chunkCount; i++)
                  ChoiceChip(
                    label: Text(_chunkLabel(i)),
                    selected: i == chunkIndex,
                    onSelected: (_) => setState(() => _chunkIndex = i),
                  ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = start; i < end; i++)
              _EpisodeNumberButton(
                episode: widget.episodes[i],
                status:
                    widget.episodeStatuses[widget.episodes[i].episodeId] ??
                    EpisodeWatchStatus.unwatched,
                hasSource: sourceIndex == null
                    ? (isStillLoading ? null : false)
                    : sourceIndex.matchesAt(i).isNotEmpty,
                onTap: () => widget.onEpisodeTap(i, widget.episodes[i]),
                onStatusChange: widget.onEpisodeStatusChange == null
                    ? null
                    : (status) => widget.onEpisodeStatusChange!(
                        widget.episodes[i],
                        status,
                      ),
                onMarkWatchedUpTo: widget.onMarkWatchedUpTo == null
                    ? null
                    : () => widget.onMarkWatchedUpTo!(widget.episodes[i]),
              ),
          ],
        ),
      ],
    );
  }

  /// 1-based, inclusive range label for chunk [index], e.g. `101-200`. The
  /// last chunk is usually partial (`201-250`).
  String _chunkLabel(int index) {
    final start = index * EpisodeNumberGrid.chunkSize + 1;
    final end = math.min(
      start + EpisodeNumberGrid.chunkSize - 1,
      widget.episodes.length,
    );
    return '$start-$end';
  }
}

enum _EpisodeQuickAction { watched, watchedUpTo, wish, dropped, unwatched }

class _EpisodeNumberButton extends StatelessWidget {
  const _EpisodeNumberButton({
    required this.episode,
    required this.status,
    required this.hasSource,
    required this.onTap,
    this.onStatusChange,
    this.onMarkWatchedUpTo,
  });

  final SubjectEpisode episode;
  final EpisodeWatchStatus status;
  final bool? hasSource;
  final VoidCallback onTap;
  final ValueChanged<EpisodeWatchStatus>? onStatusChange;
  final VoidCallback? onMarkWatchedUpTo;

  Future<void> _showMenuAtButton(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    await _presentQuickMenu(
      context,
      RelativeRect.fromRect(rect, Offset.zero & overlay.size),
    );
  }

  Future<void> _showMenuAtPointer(
    BuildContext context,
    TapUpDetails details,
  ) async {
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final local = overlay.globalToLocal(details.globalPosition);
    await _presentQuickMenu(
      context,
      RelativeRect.fromRect(
        local & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
    );
  }

  Future<void> _presentQuickMenu(
    BuildContext context,
    RelativeRect position,
  ) async {
    final selected = await showMenu<_EpisodeQuickAction>(
      context: context,
      position: position,
      items: const [
        PopupMenuItem(value: _EpisodeQuickAction.watched, child: Text('标记为看过')),
        PopupMenuItem(
          value: _EpisodeQuickAction.watchedUpTo,
          child: Text('看到本集（含之前集数）'),
        ),
        PopupMenuItem(value: _EpisodeQuickAction.wish, child: Text('标记为想看')),
        PopupMenuItem(value: _EpisodeQuickAction.dropped, child: Text('标记为抛弃')),
        PopupMenuItem(
          value: _EpisodeQuickAction.unwatched,
          child: Text('撤销标记'),
        ),
      ],
    );
    if (selected == null) return;
    switch (selected) {
      case _EpisodeQuickAction.watched:
        onStatusChange?.call(EpisodeWatchStatus.watched);
      case _EpisodeQuickAction.watchedUpTo:
        onMarkWatchedUpTo?.call();
      case _EpisodeQuickAction.wish:
        onStatusChange?.call(EpisodeWatchStatus.wish);
      case _EpisodeQuickAction.dropped:
        onStatusChange?.call(EpisodeWatchStatus.dropped);
      case _EpisodeQuickAction.unwatched:
        onStatusChange?.call(EpisodeWatchStatus.unwatched);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final numberText = episode.sort % 1 == 0
        ? episode.sort.toInt().toString().padLeft(2, '0')
        : formatEpisodeNumber(episode.sort);
    final numberLabel = Text(numberText);
    final title = episode.displayName;
    final Widget labelChild = title.isEmpty
        ? numberLabel
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              numberLabel,
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          );

    Widget buildBaseButton() {
      if (status == EpisodeWatchStatus.watched) {
        return FilledButton.tonal(
          onPressed: onTap,
          onLongPress: () => _showMenuAtButton(context),
          style: FilledButton.styleFrom(
            minimumSize: const Size(96, 40),
            backgroundColor: colorScheme.primaryContainer,
            foregroundColor: colorScheme.onPrimaryContainer,
            side: BorderSide(
              color: colorScheme.primary.withValues(alpha: 0.55),
            ),
          ),
          child: labelChild,
        );
      }

      if (status == EpisodeWatchStatus.dropped) {
        return FilledButton.tonal(
          onPressed: onTap,
          onLongPress: () => _showMenuAtButton(context),
          style: FilledButton.styleFrom(
            minimumSize: const Size(96, 40),
            backgroundColor: colorScheme.surfaceContainerHighest,
            foregroundColor: colorScheme.onSurfaceVariant,
          ),
          child: labelChild,
        );
      }

      if (hasSource == false) {
        final disabledColor = theme.disabledColor;
        return OutlinedButton(
          onPressed: onTap,
          onLongPress: () => _showMenuAtButton(context),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(96, 40),
            foregroundColor: disabledColor,
            side: BorderSide(color: disabledColor),
          ),
          child: labelChild,
        );
      }

      return FilledButton.tonal(
        onPressed: onTap,
        onLongPress: () => _showMenuAtButton(context),
        style: FilledButton.styleFrom(minimumSize: const Size(96, 40)),
        child: labelChild,
      );
    }

    Widget cell = buildBaseButton();

    switch (status) {
      case EpisodeWatchStatus.unwatched:
        break;
      case EpisodeWatchStatus.watched:
        cell = Stack(
          children: [
            cell,
            Positioned(
              top: 3,
              right: 5,
              child: IgnorePointer(
                child: Icon(
                  Icons.check_rounded,
                  key: ValueKey('episode-watched-badge-${episode.episodeId}'),
                  size: 13,
                  color: colorScheme.primary,
                ),
              ),
            ),
          ],
        );
      case EpisodeWatchStatus.wish:
        cell = Stack(
          children: [
            cell,
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _DashedBorderPainter(
                    color: colorScheme.tertiary.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 3,
              right: 5,
              child: IgnorePointer(
                child: Icon(
                  Icons.star_rounded,
                  key: ValueKey('episode-wish-badge-${episode.episodeId}'),
                  size: 13,
                  color: colorScheme.tertiary,
                ),
              ),
            ),
          ],
        );
      case EpisodeWatchStatus.dropped:
        cell = Opacity(
          opacity: 0.55,
          child: Stack(
            children: [
              cell,
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    key: ValueKey('episode-dropped-slash-${episode.episodeId}'),
                    painter: _DiagonalSlashPainter(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.55,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
    }

    return GestureDetector(
      behavior: HitTestBehavior.deferToChild,
      onSecondaryTapUp: (details) => _showMenuAtPointer(context, details),
      child: cell,
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero.andSize(size).deflate(0.6),
      const Radius.circular(20),
    );
    final path = Path()..addRRect(rrect);
    const dashWidth = 4.0;
    const dashSpace = 3.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _DiagonalSlashPainter extends CustomPainter {
  const _DiagonalSlashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawLine(
      Offset(12, size.height - 6),
      Offset(size.width - 12, 6),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _DiagonalSlashPainter oldDelegate) =>
      oldDelegate.color != color;
}

extension on Offset {
  Rect andSize(Size size) => this & size;
}
