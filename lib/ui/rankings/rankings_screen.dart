import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_spacing.dart';
import '../../data/search/search_sort_by.dart';
import '../../domain/rankings/rankings_controller.dart';
import '../../domain/subject_card.dart';
import '../common/cached_anime_image.dart';
import '../common/empty_view.dart';
import '../common/error_retry_view.dart';

class RankingsScreen extends ConsumerWidget {
  const RankingsScreen({super.key});

  void _openSubject(BuildContext context, SubjectCard item) {
    final id = item.id;
    if (id == null) return;
    final displayTitle = (item.nameCn != null && item.nameCn!.isNotEmpty)
        ? item.nameCn!
        : item.name;
    final query = <String, String>{
      if (displayTitle.isNotEmpty) 'name': displayTitle,
      if (item.imageUrl != null && item.imageUrl!.isNotEmpty)
        'imageUrl': item.imageUrl!,
    };
    final uri = Uri(
      path: '/subject/$id',
      queryParameters: query.isEmpty ? null : query,
    );
    context.push(uri.toString(), extra: item.imageUrl);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(rankingsControllerProvider);
    final notifier = ref.read(rankingsControllerProvider.notifier);
    final current = asyncState.value;
    final selectedYear = current?.selectedYear ?? notifier.selectedYear;
    final selectedTag = current?.selectedTag ?? notifier.selectedTag;
    final activeSort = current?.sortBy ?? notifier.sortBy;
    final years = recentRankingYears(ref.watch(rankingsNowClockProvider)());
    final isInitialLoading =
        asyncState.isLoading && !asyncState.hasValue && !asyncState.hasError;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bangumi 动画排行榜'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: isInitialLoading ? null : notifier.refresh,
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RankingsFilterHeader(
            years: years,
            selectedYear: selectedYear,
            selectedTag: selectedTag,
            activeSort: activeSort,
            onSortChanged: notifier.setSortBy,
            onYearChanged: notifier.setYear,
            onTagChanged: notifier.setTag,
          ),
          const Divider(height: 1),
          Expanded(
            child: asyncState.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => ErrorRetryView(
                message: '加载排行榜失败：$error',
                onRetry: notifier.refresh,
              ),
              data: (state) {
                if (state.items.isEmpty) {
                  return RefreshIndicator(
                    onRefresh: notifier.refresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 120),
                        EmptyView(
                          icon: Icons.emoji_events_outlined,
                          message: '当前筛选条件下暂无上榜动画',
                        ),
                      ],
                    ),
                  );
                }

                final padding = pagePadding(context);
                final count =
                    state.items.length + (state.isLoadingMore ? 1 : 0);

                return RefreshIndicator(
                  onRefresh: notifier.refresh,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) {
                      if (notification.depth == 0 &&
                          state.hasMore &&
                          !state.isLoadingMore &&
                          notification.metrics.pixels >=
                              notification.metrics.maxScrollExtent - 240) {
                        notifier.loadMore();
                      }
                      return false;
                    },
                    child: ListView.separated(
                      key: const Key('rankings-list'),
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(padding, 12, padding, 24),
                      itemCount: count,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        if (index >= state.items.length) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          );
                        }
                        final rank = index + 1;
                        final item = state.items[index];
                        return _RankedAnimeCard(
                          rank: rank,
                          item: item,
                          onTap: () => _openSubject(context, item),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RankingsFilterHeader extends StatelessWidget {
  const _RankingsFilterHeader({
    required this.years,
    required this.selectedYear,
    required this.selectedTag,
    required this.activeSort,
    required this.onSortChanged,
    required this.onYearChanged,
    required this.onTagChanged,
  });

  final List<int> years;
  final int? selectedYear;
  final String? selectedTag;
  final SearchSortBy activeSort;
  final ValueChanged<SearchSortBy> onSortChanged;
  final ValueChanged<int?> onYearChanged;
  final ValueChanged<String?> onTagChanged;

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: padding),
            child: SegmentedButton<SearchSortBy>(
              key: const Key('rankings-sort-switcher'),
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment<SearchSortBy>(
                  value: SearchSortBy.rankAsc,
                  icon: Icon(Icons.emoji_events_outlined, size: 16),
                  label: Text('综合排名'),
                ),
                ButtonSegment<SearchSortBy>(
                  value: SearchSortBy.collectionDesc,
                  icon: Icon(Icons.local_fire_department_outlined, size: 16),
                  label: Text('热门收藏'),
                ),
              ],
              selected: {activeSort},
              onSelectionChanged: (selection) => onSortChanged(selection.first),
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: padding),
            child: Row(
              children: [
                ChoiceChip(
                  key: const Key('rankings-year-all'),
                  label: const Text('全部'),
                  selected: selectedYear == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onYearChanged(null),
                ),
                for (final year in years) ...[
                  const SizedBox(width: 6),
                  ChoiceChip(
                    key: Key('rankings-year-$year'),
                    label: Text('$year'),
                    selected: selectedYear == year,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        onYearChanged(selectedYear == year ? null : year),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: padding),
            child: Row(
              children: [
                ChoiceChip(
                  key: const Key('rankings-tag-all'),
                  label: const Text('全部'),
                  selected: selectedTag == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onTagChanged(null),
                ),
                for (final tag in presetRankingTags) ...[
                  const SizedBox(width: 6),
                  ChoiceChip(
                    key: Key('rankings-tag-$tag'),
                    label: Text(tag),
                    selected: selectedTag == tag,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) =>
                        onTagChanged(selectedTag == tag ? null : tag),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RankedAnimeCard extends StatelessWidget {
  const _RankedAnimeCard({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final SubjectCard item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final hasNameCn = item.nameCn != null && item.nameCn!.trim().isNotEmpty;
    final primaryTitle = hasNameCn ? item.nameCn! : item.name;
    final secondaryTitle =
        hasNameCn && item.name.isNotEmpty && item.name != item.nameCn
        ? item.name
        : null;
    final score = item.score;
    final hasScore = score != null && score.isNotEmpty;
    final tags = (item.tags ?? const <String>[]).take(5).toList();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: rank <= 3 ? 1.5 : 0.5,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _RankMedalBadge(rank: rank),
              const SizedBox(width: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 68,
                  height: 96,
                  child: (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                      ? CachedAnimeImage(
                          imageUrl: item.imageUrl!,
                          fit: BoxFit.cover,
                        )
                      : Container(
                          color: colorScheme.surfaceContainerHighest,
                          child: Icon(
                            Icons.movie_outlined,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            primaryTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (hasScore) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.star_rounded,
                                  size: 15,
                                  color: colorScheme.onPrimaryContainer,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  score,
                                  style: textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colorScheme.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (secondaryTitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        secondaryTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (item.airDate != null && item.airDate!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.calendar_today_outlined,
                            size: 13,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '开播：${item.airDate}',
                            style: textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (tags.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final tag in tags)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                tag,
                                style: textTheme.labelSmall?.copyWith(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RankMedalBadge extends StatelessWidget {
  const _RankMedalBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (Color bg, Color fg, IconData? medalIcon) = switch (rank) {
      1 => (
        const Color(0xFFFFD54F),
        const Color(0xFF4E342E),
        Icons.workspace_premium,
      ),
      2 => (
        const Color(0xFFCFD8DC),
        const Color(0xFF263238),
        Icons.workspace_premium,
      ),
      3 => (
        const Color(0xFFE6A176),
        const Color(0xFF3E2723),
        Icons.workspace_premium,
      ),
      _ => (
        colorScheme.surfaceContainerHighest,
        colorScheme.onSurfaceVariant,
        null,
      ),
    };

    return Container(
      key: Key('rank-badge-$rank'),
      width: 40,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (medalIcon != null) Icon(medalIcon, size: 16, color: fg),
          Text(
            '#$rank',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
