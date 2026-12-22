// lib/ui/search/search_screen.dart
import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/search/search_history_repository.dart';
import '../../data/search/search_sort_by.dart';
import '../../domain/search/search_controller.dart';
import '../common/anime_list_item.dart';
import '../common/app_action_bar.dart';
import '../common/empty_view.dart';
import '../common/error_retry_view.dart';
import '../subject/subject_navigation.dart';

String _sortLabel(SearchSortBy sortBy) => switch (sortBy) {
  SearchSortBy.relevance => '相关度',
  SearchSortBy.ratingDesc => '评分最高',
  SearchSortBy.ratingAsc => '评分最低',
  SearchSortBy.rankAsc => '排名最高',
  SearchSortBy.rankDesc => '排名最低',
  SearchSortBy.airDateDesc => '最新开播',
  SearchSortBy.airDateAsc => '最早开播',
  SearchSortBy.collectionDesc => '最多收藏',
};

const _sortDisplayOrder = <SearchSortBy>[
  SearchSortBy.relevance,
  SearchSortBy.ratingDesc,
  SearchSortBy.ratingAsc,
  SearchSortBy.rankAsc,
  SearchSortBy.rankDesc,
  SearchSortBy.airDateDesc,
  SearchSortBy.airDateAsc,
  SearchSortBy.collectionDesc,
];

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.initialTag});

  final String? initialTag;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scheduleTag(widget.initialTag);
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTag != widget.initialTag) {
      _scheduleTag(widget.initialTag);
    }
  }

  void _scheduleTag(String? tag) {
    if (tag == null || tag.trim().isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.initialTag != tag) return;
      ref.read(searchControllerProvider.notifier).applySingleTag(tag);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _controller.clear();
    ref.read(searchControllerProvider.notifier).clearQuery();
  }

  Future<void> _showCustomTagDialog(BuildContext context) async {
    final submitted = await showDialog<String>(
      context: context,
      builder: (_) => const _CustomTagDialog(),
    );

    final trimmed = submitted?.trim() ?? '';
    if (trimmed.isEmpty || !mounted) return;
    final notifier = ref.read(searchControllerProvider.notifier);
    if (!notifier.tags.contains(trimmed)) {
      await notifier.toggleTag(trimmed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(searchControllerProvider);
    final notifier = ref.read(searchControllerProvider.notifier);
    final currentState = results.value;
    final activeSort = currentState?.sortBy ?? notifier.sortBy;
    final activeTags = currentState?.tags ?? notifier.tags;

    return Scaffold(
      appBar: AppBar(
        title: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) {
            return TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '搜索番剧名称、标签或原名...',
                border: InputBorder.none,
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (value.text.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.clear),
                        tooltip: '清空',
                        onPressed: _clearQuery,
                      ),
                    IconButton(
                      icon: const Icon(Icons.search),
                      tooltip: '搜索',
                      onPressed: () => notifier.submitSearch(_controller.text),
                    ),
                  ],
                ),
              ),
              onChanged: (text) => notifier.search(keywords: text),
              onSubmitted: notifier.submitSearch,
            );
          },
        ),
        actions: buildStandardActions(context),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildFilterBar(context, activeSort, activeTags),
          const Divider(height: 1),
          Expanded(
            child: results.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, stack) => ErrorRetryView(
                message: '搜索失败：$error',
                onRetry: notifier.retry,
              ),
              data: (searchState) => _buildDataBody(context, searchState),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(
    BuildContext context,
    SearchSortBy activeSort,
    List<String> activeTags,
  ) {
    final notifier = ref.read(searchControllerProvider.notifier);
    final customTags = activeTags.where(
      (tag) => !presetSearchTags.contains(tag),
    );
    final allDisplayTags = [...presetSearchTags, ...customTags];
    final hasNonDefaultFilter =
        activeSort != SearchSortBy.relevance || activeTags.isNotEmpty;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          PopupMenuButton<SearchSortBy>(
            key: const ValueKey('search_sort_selector'),
            initialValue: activeSort,
            tooltip: '排序方式',
            onSelected: notifier.setSortBy,
            itemBuilder: (context) => [
              for (final option in _sortDisplayOrder)
                PopupMenuItem<SearchSortBy>(
                  value: option,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (option == activeSort)
                        Icon(
                          Icons.check,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      else
                        const SizedBox(width: 16),
                      const SizedBox(width: 8),
                      Text(_sortLabel(option)),
                    ],
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sort, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    _sortLabel(activeSort),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const Icon(Icons.arrow_drop_down, size: 18),
                ],
              ),
            ),
          ),
          if (hasNonDefaultFilter) ...[
            const SizedBox(width: 8),
            ActionChip(
              avatar: const Icon(Icons.filter_alt_off, size: 16),
              label: const Text('重置筛选'),
              onPressed: notifier.clearFilters,
            ),
          ],
          const SizedBox(width: 8),
          ActionChip(
            key: const ValueKey('add_custom_tag'),
            avatar: const Icon(Icons.add, size: 16),
            label: const Text('自定义标签'),
            onPressed: () => _showCustomTagDialog(context),
          ),
          for (final tag in allDisplayTags) ...[
            const SizedBox(width: 6),
            FilterChip(
              label: Text(tag),
              selected: activeTags.contains(tag),
              onSelected: (_) => notifier.toggleTag(tag),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDataBody(BuildContext context, SearchState searchState) {
    if (!searchState.hasActiveSearch) {
      final historyAsync = ref.watch(recentSearchHistoryProvider);
      final history = historyAsync.value ?? const <SearchHistoryEntry>[];
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildDiscoveryShortcuts(context),
          if (history.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyView(icon: Icons.search, message: '输入关键词或选择标签开始搜索'),
            )
          else ...[
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '最近搜索',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                TextButton.icon(
                  onPressed: () =>
                      ref.read(searchHistoryRepositoryProvider).clearAll(),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('清空历史'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in history)
                  InputChip(
                    label: Text(entry.query),
                    onPressed: () {
                      _controller.text = entry.query;
                      _controller.selection = TextSelection.collapsed(
                        offset: entry.query.length,
                      );
                      ref
                          .read(searchControllerProvider.notifier)
                          .submitSearch(entry.query);
                    },
                    onDeleted: () => ref
                        .read(searchHistoryRepositoryProvider)
                        .deleteById(entry.id),
                  ),
              ],
            ),
          ],
        ],
      );
    }

    final cards = searchState.items;
    if (cards.isEmpty) {
      return const EmptyView(
        icon: Icons.search_off,
        message: '没有找到相关番剧，换个关键词试试',
      );
    }

    final itemCount = cards.length + (searchState.isLoadingMore ? 1 : 0);
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 200) {
          ref.read(searchControllerProvider.notifier).loadMore();
        }
        return false;
      },
      child: ListView.separated(
        padding: const EdgeInsets.all(8),
        itemCount: itemCount,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index >= cards.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final card = cards[index];
          return AnimeListItem(
            imageUrl: card.imageUrl ?? '',
            title: card.nameCn ?? card.name,
            subtitle: card.tags?.join(', ') ?? '',
            onTap: () => openSubjectDetail(context, card),
          );
        },
      ),
    );
  }

  Widget _buildDiscoveryShortcuts(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: _DiscoveryShortcutCard(
            key: const Key('search-shortcut-season'),
            icon: Icons.calendar_view_month_outlined,
            title: '季度新番',
            subtitle: '按季度浏览当季与历年番剧',
            accentColor: colorScheme.primaryContainer,
            foregroundColor: colorScheme.onPrimaryContainer,
            onTap: () => context.go('/schedule?tab=season'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _DiscoveryShortcutCard(
            key: const Key('search-shortcut-rankings'),
            icon: Icons.emoji_events_outlined,
            title: 'Bangumi 排行榜',
            subtitle: '探索高分佳作与热门收藏',
            accentColor: colorScheme.tertiaryContainer,
            foregroundColor: colorScheme.onTertiaryContainer,
            onTap: () => context.push('/rankings'),
          ),
        ),
      ],
    );
  }
}

class _DiscoveryShortcutCard extends StatelessWidget {
  const _DiscoveryShortcutCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.foregroundColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final Color foregroundColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accentColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: foregroundColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomTagDialog extends StatefulWidget {
  const _CustomTagDialog();

  @override
  State<_CustomTagDialog> createState() => _CustomTagDialogState();
}

class _CustomTagDialogState extends State<_CustomTagDialog> {
  final _tagController = TextEditingController();

  @override
  void dispose() {
    _tagController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加自定义标签'),
      content: TextField(
        key: const ValueKey('custom_tag_input'),
        controller: _tagController,
        autofocus: true,
        decoration: const InputDecoration(hintText: '输入番剧标签，例如：百合、音乐'),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_tagController.text),
          child: const Text('添加'),
        ),
      ],
    );
  }
}
