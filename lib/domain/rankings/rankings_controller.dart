// lib/domain/rankings/rankings_controller.dart
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/search/search_api.dart';
import '../../data/search/search_sort_by.dart';
import '../subject_card.dart';

part 'rankings_controller.g.dart';

const rankingsPageSize = 20;

/// Preset category/genre tags surfaced in the Bangumi rankings filter bar.
const presetRankingTags = <String>[
  'TV',
  '剧场版',
  'OVA',
  'WEB',
  '原创',
  '漫改',
  '轻改',
  '科幻',
  '奇幻',
  '日常',
  '恋爱',
  '悬疑',
];

/// Sort modes available on the rankings screen.
const rankingsSortOptions = <SearchSortBy>[
  SearchSortBy.rankAsc,
  SearchSortBy.collectionDesc,
];

/// Returns [count] calendar years descending from `now.year` down to
/// `now.year - (count - 1)`.
List<int> recentRankingYears(DateTime now, {int count = 10}) {
  return List<int>.generate(
    count,
    (index) => now.year - index,
    growable: false,
  );
}

/// Converts an optional calendar [year] into `/v2/subjects/search` `airDates`
/// bounds (`['>=YYYY-01-01', '<(YYYY+1)-01-01']`).
List<String>? rankingYearAirDatesFilter(int? year) {
  if (year == null) return null;
  return ['>=$year-01-01', '<${year + 1}-01-01'];
}

/// Clock provider for deterministic testing of ranking year chips.
@riverpod
DateTime Function() rankingsNowClock(Ref ref) => DateTime.now;

/// Immutable state for the Bangumi anime rankings screen.
class RankingsState {
  const RankingsState({
    this.selectedYear,
    this.selectedTag,
    this.sortBy = SearchSortBy.rankAsc,
    this.items = const [],
    this.isLoadingMore = false,
    this.hasMore = false,
  });

  final int? selectedYear;
  final String? selectedTag;
  final SearchSortBy sortBy;
  final List<SubjectCard> items;
  final bool isLoadingMore;
  final bool hasMore;

  RankingsState copyWith({
    int? Function()? selectedYear,
    String? Function()? selectedTag,
    SearchSortBy? sortBy,
    List<SubjectCard>? items,
    bool? isLoadingMore,
    bool? hasMore,
  }) {
    return RankingsState(
      selectedYear: selectedYear != null ? selectedYear() : this.selectedYear,
      selectedTag: selectedTag != null ? selectedTag() : this.selectedTag,
      sortBy: sortBy ?? this.sortBy,
      items: items ?? this.items,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
    );
  }
}

@riverpod
class RankingsController extends _$RankingsController {
  int? _selectedYear;
  String? _selectedTag;
  SearchSortBy _sortBy = SearchSortBy.rankAsc;
  int _requestGeneration = 0;

  int? get selectedYear => _selectedYear;
  String? get selectedTag => _selectedTag;
  SearchSortBy get sortBy => _sortBy;

  @override
  Future<RankingsState> build() async {
    _requestGeneration = 0;
    _selectedYear = null;
    _selectedTag = null;
    _sortBy = SearchSortBy.rankAsc;

    final cards = await _fetchPage(
      year: _selectedYear,
      tag: _selectedTag,
      sortBy: _sortBy,
      offset: 0,
    );

    return RankingsState(
      selectedYear: _selectedYear,
      selectedTag: _selectedTag,
      sortBy: _sortBy,
      items: cards,
      hasMore: cards.length >= rankingsPageSize,
      isLoadingMore: false,
    );
  }

  Future<void> setYear(int? year) async {
    if (_selectedYear == year && state.hasValue) return;
    _selectedYear = year;
    await _reloadFirstPage();
  }

  Future<void> setTag(String? tag) async {
    final normalized = (tag == null || tag.trim().isEmpty) ? null : tag.trim();
    if (_selectedTag == normalized && state.hasValue) return;
    _selectedTag = normalized;
    await _reloadFirstPage();
  }

  Future<void> setSortBy(SearchSortBy sortBy) async {
    if (_sortBy == sortBy && state.hasValue) return;
    _sortBy = sortBy;
    await _reloadFirstPage();
  }

  Future<void> refresh() async {
    await _reloadFirstPage();
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        state.isLoading ||
        current.isLoadingMore ||
        !current.hasMore) {
      return;
    }

    final gen = _requestGeneration;
    state = AsyncData(current.copyWith(isLoadingMore: true));

    try {
      final newCards = await _fetchPage(
        year: current.selectedYear,
        tag: current.selectedTag,
        sortBy: current.sortBy,
        offset: current.items.length,
      );
      if (!ref.mounted || gen != _requestGeneration) return;

      final existingIds = <int>{
        for (final item in current.items)
          if (item.id != null) item.id!,
      };
      final deduped = newCards
          .where((c) => c.id == null || !existingIds.contains(c.id))
          .toList();

      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...deduped],
          hasMore: newCards.length >= rankingsPageSize,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (!ref.mounted || gen != _requestGeneration) return;
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  Future<void> _reloadFirstPage() async {
    final currentYear = _selectedYear;
    final currentTag = _selectedTag;
    final currentSort = _sortBy;
    final gen = ++_requestGeneration;

    state = const AsyncLoading();

    try {
      final cards = await _fetchPage(
        year: currentYear,
        tag: currentTag,
        sortBy: currentSort,
        offset: 0,
      );
      if (!ref.mounted || gen != _requestGeneration) return;

      state = AsyncData(
        RankingsState(
          selectedYear: currentYear,
          selectedTag: currentTag,
          sortBy: currentSort,
          items: cards,
          hasMore: cards.length >= rankingsPageSize,
          isLoadingMore: false,
        ),
      );
    } catch (e, st) {
      if (!ref.mounted || gen != _requestGeneration) return;
      state = AsyncError(e, st);
    }
  }

  Future<List<SubjectCard>> _fetchPage({
    required int? year,
    required String? tag,
    required SearchSortBy sortBy,
    required int offset,
  }) async {
    final searchApi = ref.read(searchApiProvider);
    final response = await searchApi.search(
      keywords: '',
      ranks: sortBy == SearchSortBy.rankAsc ? const ['>=1'] : null,
      airDates: rankingYearAirDatesFilter(year),
      tags: tag != null ? [tag] : null,
      sortBy: sortBy,
      limit: rankingsPageSize,
      offset: offset,
    );
    return response.items.map(SubjectCard.fromSearchResult).toList();
  }
}
