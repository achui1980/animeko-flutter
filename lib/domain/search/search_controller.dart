// lib/domain/search/search_controller.dart
import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/search/search_api.dart';
import '../../data/search/search_history_repository.dart';
import '../../data/search/search_sort_by.dart';
import '../subject_card.dart';

part 'search_controller.g.dart';

const searchPageSize = 20;

/// High-frequency preset anime tags surfaced in the search filter bar.
const presetSearchTags = <String>[
  'TV',
  '剧场版',
  '原创',
  '漫画改',
  '轻小说改',
  '奇幻',
  '科幻',
  '恋爱',
  '搞笑',
  '日常',
  '悬疑',
  '热血',
];

/// Immutable snapshot of search query, active sort/tag filters, and paginated
/// results.
class SearchState {
  const SearchState({
    this.query = '',
    this.sortBy = SearchSortBy.relevance,
    this.tags = const [],
    this.items = const [],
    this.hasMore = false,
    this.isLoadingMore = false,
  });

  final String query;
  final SearchSortBy sortBy;
  final List<String> tags;
  final List<SubjectCard> items;
  final bool hasMore;
  final bool isLoadingMore;

  bool get hasActiveSearch => query.trim().isNotEmpty || tags.isNotEmpty;

  SearchState copyWith({
    String? query,
    SearchSortBy? sortBy,
    List<String>? tags,
    List<SubjectCard>? items,
    bool? hasMore,
    bool? isLoadingMore,
  }) {
    return SearchState(
      query: query ?? this.query,
      sortBy: sortBy ?? this.sortBy,
      tags: tags ?? this.tags,
      items: items ?? this.items,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

/// Delay before firing a search after the last keystroke. Overridden to
/// [Duration.zero] in tests so debounced searches run instantly.
@riverpod
Duration searchDebounceDuration(Ref ref) => const Duration(milliseconds: 400);

/// Streams the user's recent search history ordered newest-first.
@riverpod
Stream<List<SearchHistoryEntry>> recentSearchHistory(Ref ref) {
  return ref
      .watch(searchHistoryRepositoryProvider)
      .watchRecent()
      .handleError((Object _) {});
}

@riverpod
class SearchController extends _$SearchController {
  Timer? _debounce;
  String _query = '';
  SearchSortBy _sortBy = SearchSortBy.relevance;
  List<String> _tags = const [];
  int _requestGeneration = 0;

  String get query => _query;
  SearchSortBy get sortBy => _sortBy;
  List<String> get tags => _tags;

  @override
  Future<SearchState> build() async {
    ref.onDispose(() => _debounce?.cancel());
    _query = '';
    _sortBy = SearchSortBy.relevance;
    _tags = const [];
    _requestGeneration = 0;
    return const SearchState();
  }

  /// Debounced search triggered as the user types in the search box.
  void search({
    required String keywords,
    List<String>? tags,
    SearchSortBy? sortBy,
  }) {
    _debounce?.cancel();
    _requestGeneration++;
    _query = keywords;
    if (tags != null) {
      _tags = List.unmodifiable(tags);
    }
    if (sortBy != null) {
      _sortBy = sortBy;
    }

    if (_query.trim().isEmpty && _tags.isEmpty) {
      state = AsyncData(
        SearchState(query: _query, sortBy: _sortBy, tags: _tags),
      );
      return;
    }

    final gen = _requestGeneration;
    _debounce = Timer(ref.read(searchDebounceDurationProvider), () {
      unawaited(_runFirstPage(generation: gen, recordHistory: true));
    });
  }

  /// Immediately executes the current (or provided) search without waiting for
  /// keystroke debounce -- used on Enter, search icon tap, and history chip tap.
  Future<void> submitSearch([String? keywords]) async {
    _debounce?.cancel();
    if (keywords != null) {
      _query = keywords;
    }
    final gen = ++_requestGeneration;
    if (_query.trim().isEmpty && _tags.isEmpty) {
      state = AsyncData(
        SearchState(query: _query, sortBy: _sortBy, tags: _tags),
      );
      return;
    }
    await _runFirstPage(generation: gen, recordHistory: true);
  }

  /// Clears the keyword input while preserving any active sort/tag filters.
  Future<void> clearQuery() async {
    _debounce?.cancel();
    _query = '';
    final gen = ++_requestGeneration;
    if (_tags.isEmpty) {
      state = AsyncData(SearchState(query: '', sortBy: _sortBy, tags: _tags));
      return;
    }
    await _runFirstPage(generation: gen, recordHistory: false);
  }

  /// Updates [sortBy] and immediately refreshes results if a search is active.
  Future<void> setSortBy(SearchSortBy sortBy) async {
    if (_sortBy == sortBy) return;
    _debounce?.cancel();
    _sortBy = sortBy;
    final gen = ++_requestGeneration;
    if (_query.trim().isEmpty && _tags.isEmpty) {
      state = AsyncData(
        SearchState(query: _query, sortBy: _sortBy, tags: _tags),
      );
      return;
    }
    await _runFirstPage(
      generation: gen,
      recordHistory: _query.trim().isNotEmpty,
    );
  }

  /// Toggles [tag] in the active tag filter list and refreshes results.
  Future<void> toggleTag(String tag) async {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    if (_tags.contains(trimmed)) {
      _tags = List.unmodifiable(_tags.where((t) => t != trimmed));
    } else {
      _tags = List.unmodifiable([..._tags, trimmed]);
    }
    final gen = ++_requestGeneration;
    if (_query.trim().isEmpty && _tags.isEmpty) {
      state = AsyncData(
        SearchState(query: _query, sortBy: _sortBy, tags: _tags),
      );
      return;
    }
    await _runFirstPage(
      generation: gen,
      recordHistory: _query.trim().isNotEmpty,
    );
  }

  /// Replaces the active tags and searches immediately.
  Future<void> applySingleTag(String tag) async {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    _tags = [trimmed];
    final gen = ++_requestGeneration;
    await _runFirstPage(
      generation: gen,
      recordHistory: _query.trim().isNotEmpty,
    );
  }

  /// Resets sort to [SearchSortBy.relevance] and clears all selected tags.
  Future<void> clearFilters() async {
    _debounce?.cancel();
    _sortBy = SearchSortBy.relevance;
    _tags = const [];
    final gen = ++_requestGeneration;
    if (_query.trim().isEmpty) {
      state = AsyncData(
        SearchState(query: _query, sortBy: _sortBy, tags: _tags),
      );
      return;
    }
    await _runFirstPage(generation: gen, recordHistory: false);
  }

  /// Retries the current search after a failed first-page fetch.
  Future<void> retry() async {
    _debounce?.cancel();
    final gen = ++_requestGeneration;
    if (_query.trim().isEmpty && _tags.isEmpty) {
      state = AsyncData(
        SearchState(query: _query, sortBy: _sortBy, tags: _tags),
      );
      return;
    }
    await _runFirstPage(
      generation: gen,
      recordHistory: _query.trim().isNotEmpty,
    );
  }

  /// Appends the next page of search results when [SearchState.hasMore] is true.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        state.isLoading ||
        current.isLoadingMore ||
        !current.hasMore ||
        !current.hasActiveSearch) {
      return;
    }

    final gen = _requestGeneration;
    final updatingState = current.copyWith(isLoadingMore: true);
    state = AsyncData(updatingState);

    try {
      final api = ref.read(searchApiProvider);
      final response = await api.search(
        keywords: current.query.trim(),
        tags: current.tags.isEmpty ? null : current.tags,
        sortBy: current.sortBy,
        offset: current.items.length,
        limit: searchPageSize,
      );
      if (gen != _requestGeneration) return;

      final newCards = response.items
          .map(SubjectCard.fromSearchResult)
          .toList();
      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...newCards],
          hasMore: newCards.length >= searchPageSize,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (gen != _requestGeneration) return;
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  Future<void> _runFirstPage({
    required int generation,
    required bool recordHistory,
  }) async {
    final trimmedQuery = _query.trim();
    final currentTags = _tags;
    final currentSort = _sortBy;
    final rawQuery = _query;

    state = const AsyncLoading();

    if (recordHistory && trimmedQuery.isNotEmpty) {
      await _recordHistorySafe(trimmedQuery);
    }

    try {
      final api = ref.read(searchApiProvider);
      final response = await api.search(
        keywords: trimmedQuery,
        tags: currentTags.isEmpty ? null : currentTags,
        sortBy: currentSort,
        offset: 0,
        limit: searchPageSize,
      );
      if (generation != _requestGeneration) return;

      final cards = response.items.map(SubjectCard.fromSearchResult).toList();
      state = AsyncData(
        SearchState(
          query: rawQuery,
          sortBy: currentSort,
          tags: currentTags,
          items: cards,
          hasMore: cards.length >= searchPageSize,
          isLoadingMore: false,
        ),
      );
    } catch (e, st) {
      if (generation != _requestGeneration) return;
      state = AsyncError(e, st);
    }
  }

  Future<void> _recordHistorySafe(String trimmedQuery) async {
    try {
      await ref.read(searchHistoryRepositoryProvider).record(trimmedQuery);
    } catch (_) {
      // Best-effort local persistence: never block or fail search on DB error.
    }
  }
}
