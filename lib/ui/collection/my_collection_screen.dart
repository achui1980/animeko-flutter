// lib/ui/collection/my_collection_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/subject/collection_type.dart';
import '../../data/subject/subject_models.dart';
import '../../domain/auth/auth_controller.dart';
import '../../domain/auth/auth_state.dart';
import '../../domain/subject/my_collections_controller.dart';
import '../../domain/subject/watching_collection_progress_controller.dart';
import '../../domain/subject_card.dart';
import '../common/anime_cover_card.dart';
import '../common/anime_list_item.dart';
import '../common/empty_view.dart';
import '../common/error_retry_view.dart';
import '../common/login_prompt_view.dart';
import '../subject/subject_navigation.dart';
import 'watch_history_view.dart';
import 'watching_progress_widgets.dart';

class MyCollectionScreen extends ConsumerStatefulWidget {
  const MyCollectionScreen({
    super.key,
    this.initialType = CollectionType.doing,
    this.initialShowHistory = false,
  });

  final CollectionType initialType;
  final bool initialShowHistory;

  @override
  ConsumerState<MyCollectionScreen> createState() => _MyCollectionScreenState();
}

const _collectionLabels = {
  CollectionType.wish: '想看',
  CollectionType.doing: '在看',
  CollectionType.done: '看过',
  CollectionType.onHold: '搁置',
  CollectionType.dropped: '弃番',
};

enum _CollectionTab {
  wish(CollectionType.wish, '想看'),
  doing(CollectionType.doing, '在看'),
  done(CollectionType.done, '看过'),
  onHold(CollectionType.onHold, '搁置'),
  dropped(CollectionType.dropped, '弃番'),
  history(null, '历史');

  const _CollectionTab(this.collectionType, this.label);

  final CollectionType? collectionType;
  final String label;

  static _CollectionTab fromCollectionType(CollectionType type) {
    return switch (type) {
      CollectionType.wish => _CollectionTab.wish,
      CollectionType.doing => _CollectionTab.doing,
      CollectionType.done => _CollectionTab.done,
      CollectionType.onHold => _CollectionTab.onHold,
      CollectionType.dropped => _CollectionTab.dropped,
    };
  }
}

class _MyCollectionScreenState extends ConsumerState<MyCollectionScreen> {
  late _CollectionTab _selectedTab;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isGridView = false;
  bool _editMode = false;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialShowHistory
        ? _CollectionTab.history
        : _CollectionTab.fromCollectionType(widget.initialType);
  }

  @override
  void didUpdateWidget(covariant MyCollectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialShowHistory != widget.initialShowHistory ||
        oldWidget.initialType != widget.initialType) {
      _selectedTab = widget.initialShowHistory
          ? _CollectionTab.history
          : _CollectionTab.fromCollectionType(widget.initialType);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAuthenticated =
        ref.watch(authControllerProvider) is AuthAuthenticated;
    final selectedCollectionType = _selectedTab.collectionType;
    final isHistoryTab = selectedCollectionType == null;
    final showCollectionContent = !isHistoryTab && isAuthenticated;

    return Scaffold(
      appBar: AppBar(
        title: const Text('我的收藏'),
        actions: [
          if (showCollectionContent) ...[
            IconButton(
              key: const Key('collection_view_toggle'),
              icon: Icon(_isGridView ? Icons.view_list : Icons.grid_view),
              tooltip: _isGridView ? '切换列表视图' : '切换海报墙视图',
              onPressed: () => setState(() => _isGridView = !_isGridView),
            ),
            IconButton(
              icon: Icon(_editMode ? Icons.check : Icons.edit),
              tooltip: _editMode ? '完成' : '编辑',
              onPressed: () => setState(() => _editMode = !_editMode),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<_CollectionTab>(
                showSelectedIcon: false,
                segments: _CollectionTab.values
                    .map(
                      (tab) => ButtonSegment<_CollectionTab>(
                        value: tab,
                        label: Text(tab.label),
                      ),
                    )
                    .toList(),
                selected: {_selectedTab},
                onSelectionChanged: (selection) => setState(() {
                  _selectedTab = selection.first;
                  if (_selectedTab == _CollectionTab.history) {
                    _editMode = false;
                  }
                }),
              ),
            ),
          ),
          if (isHistoryTab || isAuthenticated)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: TextField(
                key: const Key('collection_search_field'),
                controller: _searchController,
                onChanged: (value) => setState(() => _searchQuery = value),
                decoration: InputDecoration(
                  hintText: isHistoryTab ? '搜索观看历史...' : '搜索番剧名称...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          Expanded(
            child: isHistoryTab
                ? WatchHistoryView(filterQuery: _searchQuery)
                : !isAuthenticated
                ? const LoginPromptView(message: '登录后即可查看你的收藏')
                : _buildCollectionTabBody(selectedCollectionType),
          ),
        ],
      ),
    );
  }

  Widget _buildCollectionTabBody(CollectionType selectedType) {
    final provider = myCollectionsControllerProvider(type: selectedType);
    final items = ref.watch(provider);
    return items.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, stack) => ErrorRetryView(
        message: '加载失败：$error',
        onRetry: () => ref.invalidate(provider),
      ),
      data: (page) => _CollectionList(
        type: selectedType,
        subjects: page.items,
        imageUrls: page.imageUrls,
        hasMore: page.hasMore,
        editMode: _editMode,
        isGridView: _isGridView,
        filterQuery: _searchQuery,
      ),
    );
  }
}

class _CollectionList extends ConsumerStatefulWidget {
  const _CollectionList({
    required this.type,
    required this.subjects,
    required this.imageUrls,
    required this.hasMore,
    required this.editMode,
    required this.isGridView,
    required this.filterQuery,
  });

  final CollectionType type;
  final List<MyCollectionSubject> subjects;
  final Map<int, String> imageUrls;
  final bool hasMore;
  final bool editMode;
  final bool isGridView;
  final String filterQuery;

  @override
  ConsumerState<_CollectionList> createState() => _CollectionListState();
}

class _CollectionListState extends ConsumerState<_CollectionList> {
  bool _loadingMore = false;
  bool _loadMoreFailed = false;

  Future<void> _loadMore() async {
    setState(() {
      _loadingMore = true;
      _loadMoreFailed = false;
    });
    try {
      await ref
          .read(myCollectionsControllerProvider(type: widget.type).notifier)
          .loadMore();
    } catch (_) {
      if (mounted) setState(() => _loadMoreFailed = true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  List<MyCollectionSubject> _filteredSubjects() {
    final query = widget.filterQuery.trim().toLowerCase();
    if (query.isEmpty) return widget.subjects;
    return widget.subjects.where((subject) {
      final cn = subject.nameCn.toLowerCase();
      return cn.contains(query) || subject.name.toLowerCase().contains(query);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.subjects.isEmpty) {
      return const EmptyView(message: '还没有收藏任何番剧');
    }
    final filtered = _filteredSubjects();
    if (filtered.isEmpty) {
      return const EmptyView(message: '未找到匹配的番剧');
    }

    final isFiltering = widget.filterQuery.trim().isNotEmpty;
    final showFooter = !isFiltering && (widget.hasMore || _loadMoreFailed);

    Future<void> handleRefresh() async {
      if (widget.type == CollectionType.doing) {
        invalidateWatchingProgressCache();
        ref.invalidate(watchingSubjectProgressProvider);
      }
      ref.invalidate(myCollectionsControllerProvider(type: widget.type));
      try {
        await ref.read(
          myCollectionsControllerProvider(type: widget.type).future,
        );
      } catch (_) {
        // Error state is handled by _buildCollectionTabBody's ErrorRetryView.
      }
    }

    return RefreshIndicator(
      onRefresh: handleRefresh,
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (notification) {
          final metrics = notification.metrics;
          if (!isFiltering &&
              widget.hasMore &&
              !_loadingMore &&
              metrics.pixels >= metrics.maxScrollExtent - 40) {
            _loadMore();
          }
          return false;
        },
        child: widget.isGridView
            ? _buildGridView(filtered, showFooter)
            : _buildListView(filtered, showFooter),
      ),
    );
  }

  Widget _buildListView(List<MyCollectionSubject> items, bool showFooter) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: items.length + (showFooter ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return _buildFooter();
        }
        final subject = items[index];
        final card = SubjectCard.fromMyCollectionSubject(
          subject,
          imageUrl: widget.imageUrls[subject.subjectId],
        );
        final title = (card.nameCn != null && card.nameCn!.isNotEmpty)
            ? card.nameCn!
            : card.name;
        if (widget.type == CollectionType.doing) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: WatchingCollectionListCard(
              subjectId: subject.subjectId,
              imageUrl: card.imageUrl ?? '',
              title: title,
              subtitle: _collectionLabels[widget.type],
              onTap: widget.editMode
                  ? null
                  : () => openSubjectDetail(context, card),
              trailing: widget.editMode
                  ? _StatusMenuButton(
                      subjectId: subject.subjectId,
                      currentType: widget.type,
                    )
                  : null,
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Stack(
            children: [
              AnimeListItem(
                imageUrl: card.imageUrl ?? '',
                title: title,
                subtitle: _collectionLabels[widget.type] ?? '',
                onTap: widget.editMode
                    ? null
                    : () => openSubjectDetail(context, card),
              ),
              if (widget.editMode)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: _StatusMenuButton(
                    subjectId: subject.subjectId,
                    currentType: widget.type,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildGridView(List<MyCollectionSubject> items, bool showFooter) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(12),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.56,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final subject = items[index];
              final card = SubjectCard.fromMyCollectionSubject(
                subject,
                imageUrl: widget.imageUrls[subject.subjectId],
              );
              final title = (card.nameCn != null && card.nameCn!.isNotEmpty)
                  ? card.nameCn!
                  : card.name;
              final editButton = widget.editMode
                  ? _StatusMenuButton(
                      subjectId: subject.subjectId,
                      currentType: widget.type,
                    )
                  : null;
              if (widget.type == CollectionType.doing) {
                return WatchingCollectionGridCard(
                  subjectId: subject.subjectId,
                  imageUrl: card.imageUrl ?? '',
                  title: title,
                  subtitle: _collectionLabels[widget.type],
                  onTap: widget.editMode
                      ? null
                      : () => openSubjectDetail(context, card),
                  editTrailing: editButton,
                );
              }
              return Stack(
                children: [
                  Positioned.fill(
                    child: AnimeCoverCard(
                      imageUrl: card.imageUrl ?? '',
                      title: title,
                      subtitle: _collectionLabels[widget.type],
                      onTap: widget.editMode
                          ? null
                          : () => openSubjectDetail(context, card),
                    ),
                  ),
                  if (editButton != null)
                    Positioned(top: 6, right: 6, child: editButton),
                ],
              );
            }, childCount: items.length),
          ),
        ),
        if (showFooter) SliverToBoxAdapter(child: _buildFooter()),
      ],
    );
  }

  Widget _buildFooter() {
    if (_loadMoreFailed) {
      return Center(
        child: TextButton(onPressed: _loadMore, child: const Text('加载失败，点击重试')),
      );
    }
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return const SizedBox.shrink();
  }
}

class _StatusMenuButton extends ConsumerWidget {
  const _StatusMenuButton({required this.subjectId, required this.currentType});

  final int subjectId;
  final CollectionType currentType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Material(
      color: Colors.black45,
      shape: const CircleBorder(),
      child: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, color: Colors.white),
        tooltip: '更改收藏状态',
        onSelected: (value) => _handleSelected(context, ref, value),
        itemBuilder: (context) => [
          ..._collectionLabels.entries.map(
            (entry) => PopupMenuItem<String>(
              value: entry.key.name,
              child: Text(
                entry.key == currentType ? '${entry.value} ✓' : entry.value,
              ),
            ),
          ),
          const PopupMenuDivider(),
          const PopupMenuItem<String>(
            value: '_remove',
            child: Text('移除收藏', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSelected(
    BuildContext context,
    WidgetRef ref,
    String value,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final notifier = ref.read(
      myCollectionsControllerProvider(type: currentType).notifier,
    );
    try {
      if (value == '_remove') {
        await notifier.removeSubject(subjectId);
      } else {
        final targetType = CollectionType.values.firstWhere(
          (t) => t.name == value,
        );
        await notifier.updateSubjectStatus(subjectId, targetType);
      }
    } catch (error) {
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            value == '_remove' ? '移除收藏失败：$error' : '更新收藏状态失败：$error',
          ),
        ),
      );
    }
  }
}
