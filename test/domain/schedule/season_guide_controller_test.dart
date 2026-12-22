import 'package:animeko_flutter/data/schedule/schedule_api.dart';
import 'package:animeko_flutter/data/schedule/season_models.dart';
import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:animeko_flutter/domain/schedule/season_guide_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockScheduleApi extends Mock implements ScheduleApi {}

class _MockSearchApi extends Mock implements SearchApi {}

SubjectSearchResult _fakeResult(int id, {String score = '8.2'}) {
  return SubjectSearchResult(
    id: id,
    name: 'Original $id',
    nameCn: '番剧 $id',
    imageLarge: 'https://example.com/$id.jpg',
    airDate: '2026-10-05',
    tags: const [SubjectTag(name: 'TV', count: 50)],
    score: score,
  );
}

void main() {
  late _MockScheduleApi scheduleApi;
  late _MockSearchApi searchApi;

  setUpAll(() {
    registerFallbackValue(SearchSortBy.collectionDesc);
  });

  setUp(() {
    scheduleApi = _MockScheduleApi();
    searchApi = _MockSearchApi();
  });

  ProviderContainer makeContainer({DateTime? now}) {
    final container = ProviderContainer(
      overrides: [
        scheduleApiProvider.overrideWithValue(scheduleApi),
        searchApiProvider.overrideWithValue(searchApi),
        if (now != null) seasonNowClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test(
    'build sorts seasons newest-first, selects current season matching clock, and queries first page',
    () async {
      when(() => scheduleApi.getSeasonList()).thenAnswer(
        (_) async => const [
          SeasonInfo(year: 2026, season: AnimeSeason.summer, id: '2026q3'),
          SeasonInfo(year: 2027, season: AnimeSeason.winter, id: '2027q1'),
          SeasonInfo(year: 2026, season: AnimeSeason.autumn, id: '2026q4'),
        ],
      );
      when(
        () => searchApi.search(
          keywords: any(named: 'keywords'),
          airDates: any(named: 'airDates'),
          sortBy: any(named: 'sortBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        ),
      ).thenAnswer(
        (_) async => SearchResponse(items: [_fakeResult(1), _fakeResult(2)]),
      );

      final container = makeContainer(now: DateTime(2026, 11, 15));
      final state = await container.read(seasonGuideControllerProvider.future);

      expect(state.seasons.map((s) => s.id).toList(), [
        '2027q1',
        '2026q4',
        '2026q3',
      ]);
      expect(state.selectedSeason?.id, '2026q4');
      expect(state.sortBy, SearchSortBy.collectionDesc);
      expect(state.items, hasLength(2));
      expect(state.hasMore, isFalse);

      verify(
        () => searchApi.search(
          keywords: '',
          airDates: const ['>=2026-10-01', '<2027-01-01'],
          sortBy: SearchSortBy.collectionDesc,
          limit: seasonGuidePageSize,
          offset: 0,
        ),
      ).called(1);
    },
  );

  test(
    'falls back to generated recent seasons when getSeasonList returns empty',
    () async {
      when(() => scheduleApi.getSeasonList()).thenAnswer((_) async => const []);
      when(
        () => searchApi.search(
          keywords: any(named: 'keywords'),
          airDates: any(named: 'airDates'),
          sortBy: any(named: 'sortBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        ),
      ).thenAnswer((_) async => const SearchResponse(items: []));

      final container = makeContainer(now: DateTime(2026, 4, 20));
      final state = await container.read(seasonGuideControllerProvider.future);

      expect(state.seasons, isNotEmpty);
      expect(state.selectedSeason?.year, 2026);
      expect(state.selectedSeason?.season, AnimeSeason.spring);
    },
  );

  test(
    'selectSeason and setSortBy re-query from offset 0 with updated filters',
    () async {
      const sAutumn = SeasonInfo(
        year: 2026,
        season: AnimeSeason.autumn,
        id: '2026q4',
      );
      const sSummer = SeasonInfo(
        year: 2026,
        season: AnimeSeason.summer,
        id: '2026q3',
      );
      when(
        () => scheduleApi.getSeasonList(),
      ).thenAnswer((_) async => const [sAutumn, sSummer]);
      when(
        () => searchApi.search(
          keywords: any(named: 'keywords'),
          airDates: any(named: 'airDates'),
          sortBy: any(named: 'sortBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        ),
      ).thenAnswer((_) async => SearchResponse(items: [_fakeResult(10)]));

      final container = makeContainer(now: DateTime(2026, 10, 10));
      await container.read(seasonGuideControllerProvider.future);

      final notifier = container.read(seasonGuideControllerProvider.notifier);
      await notifier.selectSeason(sSummer);

      verify(
        () => searchApi.search(
          keywords: '',
          airDates: const ['>=2026-07-01', '<2026-10-01'],
          sortBy: SearchSortBy.collectionDesc,
          limit: seasonGuidePageSize,
          offset: 0,
        ),
      ).called(1);

      await notifier.setSortBy(SearchSortBy.ratingDesc);

      verify(
        () => searchApi.search(
          keywords: '',
          airDates: const ['>=2026-07-01', '<2026-10-01'],
          sortBy: SearchSortBy.ratingDesc,
          limit: seasonGuidePageSize,
          offset: 0,
        ),
      ).called(1);

      final updated = container.read(seasonGuideControllerProvider).value!;
      expect(updated.selectedSeason, sSummer);
      expect(updated.sortBy, SearchSortBy.ratingDesc);
    },
  );

  test('loadMore appends next page and refresh reloads first page', () async {
    const sAutumn = SeasonInfo(
      year: 2026,
      season: AnimeSeason.autumn,
      id: '2026q4',
    );
    when(
      () => scheduleApi.getSeasonList(),
    ).thenAnswer((_) async => const [sAutumn]);
    when(
      () => searchApi.search(
        keywords: '',
        airDates: const ['>=2026-10-01', '<2027-01-01'],
        sortBy: SearchSortBy.collectionDesc,
        limit: seasonGuidePageSize,
        offset: 0,
      ),
    ).thenAnswer(
      (_) async => SearchResponse(
        items: List.generate(seasonGuidePageSize, (i) => _fakeResult(i + 1)),
      ),
    );
    when(
      () => searchApi.search(
        keywords: '',
        airDates: const ['>=2026-10-01', '<2027-01-01'],
        sortBy: SearchSortBy.collectionDesc,
        limit: seasonGuidePageSize,
        offset: seasonGuidePageSize,
      ),
    ).thenAnswer((_) async => SearchResponse(items: [_fakeResult(99)]));

    final container = makeContainer(now: DateTime(2026, 10, 10));
    final initial = await container.read(seasonGuideControllerProvider.future);
    expect(initial.hasMore, isTrue);
    expect(initial.items, hasLength(seasonGuidePageSize));

    final notifier = container.read(seasonGuideControllerProvider.notifier);
    await notifier.loadMore();

    final afterMore = container.read(seasonGuideControllerProvider).value!;
    expect(afterMore.items, hasLength(seasonGuidePageSize + 1));
    expect(afterMore.hasMore, isFalse);

    await notifier.refresh();
    final afterRefresh = container.read(seasonGuideControllerProvider).value!;
    expect(afterRefresh.items, hasLength(seasonGuidePageSize));
  });
}
