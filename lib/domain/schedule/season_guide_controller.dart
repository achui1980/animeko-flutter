// lib/domain/schedule/season_guide_controller.dart
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/schedule/schedule_api.dart';
import '../../data/schedule/season_models.dart';
import '../../data/search/search_api.dart';
import '../../data/search/search_sort_by.dart';
import '../subject_card.dart';

part 'season_guide_controller.g.dart';

const seasonGuidePageSize = 24;

/// Sort modes exposed on the seasonal anime guide view.
const seasonGuideSortOptions = <SearchSortBy>[
  SearchSortBy.collectionDesc,
  SearchSortBy.ratingDesc,
  SearchSortBy.airDateDesc,
];

/// Generates recent seasons newest-first starting from [now]'s calendar quarter.
List<SeasonInfo> generateRecentSeasons(DateTime now, {int count = 8}) {
  final result = <SeasonInfo>[];
  var year = now.year;
  var quarter = AnimeSeason.fromMonth(now.month).quarter;
  for (var i = 0; i < count; i++) {
    final season = switch (quarter) {
      1 => AnimeSeason.winter,
      2 => AnimeSeason.spring,
      3 => AnimeSeason.summer,
      _ => AnimeSeason.autumn,
    };
    result.add(SeasonInfo.forYearSeason(year, season));
    quarter--;
    if (quarter < 1) {
      quarter = 4;
      year--;
    }
  }
  return List.unmodifiable(result);
}

/// Clock provider for deterministic testing of current-season selection.
@riverpod
DateTime Function() seasonNowClock(Ref ref) => DateTime.now;

/// Immutable state for the seasonal anime guide tab.
class SeasonGuideState {
  const SeasonGuideState({
    this.seasons = const [],
    this.selectedSeason,
    this.sortBy = SearchSortBy.collectionDesc,
    this.items = const [],
    this.isLoadingMore = false,
    this.hasMore = false,
  });

  final List<SeasonInfo> seasons;
  final SeasonInfo? selectedSeason;
  final SearchSortBy sortBy;
  final List<SubjectCard> items;
  final bool isLoadingMore;
  final bool hasMore;

  SeasonGuideState copyWith({
    List<SeasonInfo>? seasons,
    SeasonInfo? selectedSeason,
    SearchSortBy? sortBy,
    List<SubjectCard>? items,
    bool? isLoadingMore,
    bool? hasMore,
  }) {
    return SeasonGuideState(
      seasons: seasons ?? this.seasons,
      selectedSeason: selectedSeason ?? this.selectedSeason,
      sortBy: sortBy ?? this.sortBy,
      items: items ?? this.items,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
    );
  }
}

@riverpod
class SeasonGuideController extends _$SeasonGuideController {
  List<SeasonInfo> _seasons = const [];
  SeasonInfo? _selectedSeason;
  SearchSortBy _sortBy = SearchSortBy.collectionDesc;
  int _requestGeneration = 0;

  List<SeasonInfo> get seasons => _seasons;
  SeasonInfo? get selectedSeason => _selectedSeason;
  SearchSortBy get sortBy => _sortBy;

  @override
  Future<SeasonGuideState> build() async {
    _requestGeneration = 0;
    _sortBy = SearchSortBy.collectionDesc;

    final now = ref.watch(seasonNowClockProvider)();
    final scheduleApi = ref.watch(scheduleApiProvider);

    List<SeasonInfo> fetched;
    try {
      fetched = await scheduleApi.getSeasonList();
    } catch (_) {
      fetched = const [];
    }

    final sorted = fetched.isEmpty
        ? generateRecentSeasons(now)
        : (List<SeasonInfo>.of(fetched)..sort(SeasonInfo.compareNewestFirst));

    _seasons = List.unmodifiable(sorted);
    final currentSeason = AnimeSeason.fromMonth(now.month);
    _selectedSeason = _seasons.firstWhere(
      (s) => s.year == now.year && s.season == currentSeason,
      orElse: () => _seasons.first,
    );

    final cards = await _fetchPage(
      season: _selectedSeason!,
      sortBy: _sortBy,
      offset: 0,
    );

    return SeasonGuideState(
      seasons: _seasons,
      selectedSeason: _selectedSeason,
      sortBy: _sortBy,
      items: cards,
      hasMore: cards.length >= seasonGuidePageSize,
      isLoadingMore: false,
    );
  }

  Future<void> selectSeason(SeasonInfo season) async {
    if (_selectedSeason == season && state.hasValue) return;
    _selectedSeason = season;
    await _reloadFirstPage();
  }

  Future<void> setSortBy(SearchSortBy sortBy) async {
    if (_sortBy == sortBy && state.hasValue) return;
    _sortBy = sortBy;
    await _reloadFirstPage();
  }

  Future<void> refresh() async {
    if (_seasons.isEmpty) {
      ref.invalidateSelf();
      await future;
      return;
    }
    await _reloadFirstPage();
  }

  Future<void> loadMore() async {
    final current = state.value;
    final activeSeason = current?.selectedSeason;
    if (current == null ||
        activeSeason == null ||
        state.isLoading ||
        current.isLoadingMore ||
        !current.hasMore) {
      return;
    }

    final gen = _requestGeneration;
    state = AsyncData(current.copyWith(isLoadingMore: true));

    try {
      final newCards = await _fetchPage(
        season: activeSeason,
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
          hasMore: newCards.length >= seasonGuidePageSize,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (!ref.mounted || gen != _requestGeneration) return;
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  Future<void> _reloadFirstPage() async {
    final activeSeason = _selectedSeason;
    if (activeSeason == null) return;
    final currentSort = _sortBy;
    final currentSeasons = _seasons;
    final gen = ++_requestGeneration;

    state = const AsyncLoading();

    try {
      final cards = await _fetchPage(
        season: activeSeason,
        sortBy: currentSort,
        offset: 0,
      );
      if (!ref.mounted || gen != _requestGeneration) return;

      state = AsyncData(
        SeasonGuideState(
          seasons: currentSeasons,
          selectedSeason: activeSeason,
          sortBy: currentSort,
          items: cards,
          hasMore: cards.length >= seasonGuidePageSize,
          isLoadingMore: false,
        ),
      );
    } catch (e, st) {
      if (!ref.mounted || gen != _requestGeneration) return;
      state = AsyncError(e, st);
    }
  }

  Future<List<SubjectCard>> _fetchPage({
    required SeasonInfo season,
    required SearchSortBy sortBy,
    required int offset,
  }) async {
    final searchApi = ref.read(searchApiProvider);
    final response = await searchApi.search(
      keywords: '',
      airDates: season.airDatesFilter,
      sortBy: sortBy,
      limit: seasonGuidePageSize,
      offset: offset,
    );
    return response.items.map(SubjectCard.fromSearchResult).toList();
  }
}
