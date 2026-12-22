import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:animeko_flutter/domain/rankings/rankings_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSearchApi extends Mock implements SearchApi {}

SubjectSearchResult _fakeResult(int id, {String score = '9.0'}) {
  return SubjectSearchResult(
    id: id,
    name: 'Ranked $id',
    nameCn: '上榜番剧 $id',
    imageLarge: 'https://example.com/$id.jpg',
    airDate: '2025-04-01',
    tags: const [SubjectTag(name: 'TV', count: 100)],
    score: score,
  );
}

void main() {
  late _MockSearchApi searchApi;

  setUpAll(() {
    registerFallbackValue(SearchSortBy.rankAsc);
  });

  setUp(() {
    searchApi = _MockSearchApi();
  });

  ProviderContainer makeContainer({DateTime? now}) {
    final container = ProviderContainer(
      overrides: [
        searchApiProvider.overrideWithValue(searchApi),
        if (now != null) rankingsNowClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test(
    'build defaults to rankAsc with ranks >=1 and no year/tag filters',
    () async {
      when(
        () => searchApi.search(
          keywords: any(named: 'keywords'),
          ranks: any(named: 'ranks'),
          airDates: any(named: 'airDates'),
          tags: any(named: 'tags'),
          sortBy: any(named: 'sortBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        ),
      ).thenAnswer(
        (_) async => SearchResponse(items: [_fakeResult(1), _fakeResult(2)]),
      );

      final container = makeContainer(now: DateTime(2026, 12, 22));
      final state = await container.read(rankingsControllerProvider.future);

      expect(state.selectedYear, isNull);
      expect(state.selectedTag, isNull);
      expect(state.sortBy, SearchSortBy.rankAsc);
      expect(state.items, hasLength(2));

      verify(
        () => searchApi.search(
          keywords: '',
          ranks: const ['>=1'],
          airDates: null,
          tags: null,
          sortBy: SearchSortBy.rankAsc,
          limit: rankingsPageSize,
          offset: 0,
        ),
      ).called(1);
    },
  );

  test(
    'setYear, setTag, and setSortBy(collectionDesc) forward expected filters',
    () async {
      when(
        () => searchApi.search(
          keywords: any(named: 'keywords'),
          ranks: any(named: 'ranks'),
          airDates: any(named: 'airDates'),
          tags: any(named: 'tags'),
          sortBy: any(named: 'sortBy'),
          limit: any(named: 'limit'),
          offset: any(named: 'offset'),
        ),
      ).thenAnswer((_) async => SearchResponse(items: [_fakeResult(1)]));

      final container = makeContainer(now: DateTime(2026, 12, 22));
      await container.read(rankingsControllerProvider.future);
      final notifier = container.read(rankingsControllerProvider.notifier);

      await notifier.setYear(2025);
      verify(
        () => searchApi.search(
          keywords: '',
          ranks: const ['>=1'],
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          tags: null,
          sortBy: SearchSortBy.rankAsc,
          limit: rankingsPageSize,
          offset: 0,
        ),
      ).called(1);

      await notifier.setTag('剧场版');
      verify(
        () => searchApi.search(
          keywords: '',
          ranks: const ['>=1'],
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          tags: const ['剧场版'],
          sortBy: SearchSortBy.rankAsc,
          limit: rankingsPageSize,
          offset: 0,
        ),
      ).called(1);

      await notifier.setSortBy(SearchSortBy.collectionDesc);
      verify(
        () => searchApi.search(
          keywords: '',
          ranks: null,
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          tags: const ['剧场版'],
          sortBy: SearchSortBy.collectionDesc,
          limit: rankingsPageSize,
          offset: 0,
        ),
      ).called(1);

      final state = container.read(rankingsControllerProvider).value!;
      expect(state.selectedYear, 2025);
      expect(state.selectedTag, '剧场版');
      expect(state.sortBy, SearchSortBy.collectionDesc);
    },
  );

  test('loadMore paginates and refresh reloads from offset 0', () async {
    when(
      () => searchApi.search(
        keywords: '',
        ranks: const ['>=1'],
        airDates: null,
        tags: null,
        sortBy: SearchSortBy.rankAsc,
        limit: rankingsPageSize,
        offset: 0,
      ),
    ).thenAnswer(
      (_) async => SearchResponse(
        items: List.generate(rankingsPageSize, (i) => _fakeResult(i + 1)),
      ),
    );
    when(
      () => searchApi.search(
        keywords: '',
        ranks: const ['>=1'],
        airDates: null,
        tags: null,
        sortBy: SearchSortBy.rankAsc,
        limit: rankingsPageSize,
        offset: rankingsPageSize,
      ),
    ).thenAnswer((_) async => SearchResponse(items: [_fakeResult(500)]));

    final container = makeContainer(now: DateTime(2026, 12, 22));
    final initial = await container.read(rankingsControllerProvider.future);
    expect(initial.hasMore, isTrue);

    final notifier = container.read(rankingsControllerProvider.notifier);
    await notifier.loadMore();

    final afterMore = container.read(rankingsControllerProvider).value!;
    expect(afterMore.items, hasLength(rankingsPageSize + 1));
    expect(afterMore.hasMore, isFalse);

    await notifier.refresh();
    final afterRefresh = container.read(rankingsControllerProvider).value!;
    expect(afterRefresh.items, hasLength(rankingsPageSize));
  });

  test('recentRankingYears returns current year down to currentYear - 9', () {
    final years = recentRankingYears(DateTime(2026, 12, 22));
    expect(years, [2026, 2025, 2024, 2023, 2022, 2021, 2020, 2019, 2018, 2017]);
  });
}
