import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme/app_spacing.dart';
import '../../data/schedule/season_models.dart';
import '../../data/search/search_sort_by.dart';
import '../../domain/schedule/season_guide_controller.dart';
import '../../domain/subject_card.dart';
import '../common/anime_cover_card.dart';
import '../common/empty_view.dart';
import '../common/error_retry_view.dart';

String _seasonSortLabel(SearchSortBy sortBy) => switch (sortBy) {
  SearchSortBy.collectionDesc => '热门追番',
  SearchSortBy.ratingDesc => '评分最高',
  SearchSortBy.airDateDesc => '最新开播',
  _ => '热门追番',
};

int _seasonGridColumns(double width) => (width / 150).floor().clamp(3, 7);

class SeasonGuideView extends ConsumerWidget {
  const SeasonGuideView({super.key});

  void _openSubject(BuildContext context, SubjectCard card) {
    final id = card.id;
    if (id == null) return;
    final displayTitle = (card.nameCn != null && card.nameCn!.isNotEmpty)
        ? card.nameCn!
        : card.name;
    final query = <String, String>{
      if (displayTitle.isNotEmpty) 'name': displayTitle,
      if (card.imageUrl != null && card.imageUrl!.isNotEmpty)
        'imageUrl': card.imageUrl!,
    };
    final uri = Uri(
      path: '/subject/$id',
      queryParameters: query.isEmpty ? null : query,
    );
    context.push(uri.toString(), extra: card.imageUrl);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncState = ref.watch(seasonGuideControllerProvider);
    final notifier = ref.read(seasonGuideControllerProvider.notifier);
    final current = asyncState.value;
    final seasons = current?.seasons ?? notifier.seasons;
    final selectedSeason = current?.selectedSeason ?? notifier.selectedSeason;
    final activeSort = current?.sortBy ?? notifier.sortBy;
    final padding = pagePadding(context);
    final width = MediaQuery.of(context).size.width;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (seasons.isNotEmpty)
          _SeasonSelectorBar(
            seasons: seasons,
            selectedSeason: selectedSeason,
            onSelected: notifier.selectSeason,
          ),
        _SeasonSortBar(
          activeSort: activeSort,
          onSortChanged: notifier.setSortBy,
        ),
        const Divider(height: 1),
        Expanded(
          child: asyncState.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => ErrorRetryView(
              message: '加载季度新番失败：$error',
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
                        icon: Icons.calendar_month_outlined,
                        message: '该季度暂无收录番剧',
                      ),
                    ],
                  ),
                );
              }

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
                  child: CustomScrollView(
                    key: const Key('season-guide-grid'),
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          padding,
                          12,
                          padding,
                          state.isLoadingMore ? 8 : 24,
                        ),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: _seasonGridColumns(width),
                                childAspectRatio: 0.45,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                              ),
                          delegate: SliverChildBuilderDelegate((
                            context,
                            index,
                          ) {
                            final card = state.items[index];
                            final title =
                                (card.nameCn != null && card.nameCn!.isNotEmpty)
                                ? card.nameCn!
                                : card.name;
                            return AnimeCoverCard(
                              imageUrl: card.imageUrl ?? '',
                              title: title,
                              subtitle: card.airDate,
                              scoreBadge: card.score,
                              onTap: () => _openSubject(context, card),
                            );
                          }, childCount: state.items.length),
                        ),
                      ),
                      if (state.isLoadingMore)
                        const SliverToBoxAdapter(
                          child: Padding(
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
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SeasonSelectorBar extends StatelessWidget {
  const _SeasonSelectorBar({
    required this.seasons,
    required this.selectedSeason,
    required this.onSelected,
  });

  final List<SeasonInfo> seasons;
  final SeasonInfo? selectedSeason;
  final ValueChanged<SeasonInfo> onSelected;

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(padding, 4, padding, 4),
      child: Row(
        children: [
          for (var i = 0; i < seasons.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            ChoiceChip(
              key: Key('season-chip-${seasons[i].id}'),
              label: Text(seasons[i].displayLabel),
              selected: seasons[i] == selectedSeason,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(seasons[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _SeasonSortBar extends StatelessWidget {
  const _SeasonSortBar({required this.activeSort, required this.onSortChanged});

  final SearchSortBy activeSort;
  final ValueChanged<SearchSortBy> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final padding = pagePadding(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(padding, 2, padding, 8),
      child: Row(
        children: [
          for (var i = 0; i < seasonGuideSortOptions.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            ChoiceChip(
              key: Key('season-sort-${seasonGuideSortOptions[i].name}'),
              label: Text(_seasonSortLabel(seasonGuideSortOptions[i])),
              selected: seasonGuideSortOptions[i] == activeSort,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSortChanged(seasonGuideSortOptions[i]),
            ),
          ],
        ],
      ),
    );
  }
}
