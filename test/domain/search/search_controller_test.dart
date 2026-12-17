import 'dart:async';

import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_history_repository.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:animeko_flutter/domain/search/search_controller.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSearchApi extends Mock implements SearchApi {}

SubjectSearchResult _result(int id, String name) => SubjectSearchResult(
  id: id,
  name: name,
  nameCn: '$name CN',
  imageLarge: 'https://example.com/$id.jpg',
  airDate: '2023-09-29',
  tags: const [],
);

void main() {
  setUpAll(() {
    registerFallbackValue(SearchSortBy.relevance);
  });

  late MockSearchApi api;
  late AppDatabase db;
  late SearchHistoryRepository historyRepo;
  late ProviderContainer container;

  setUp(() {
    api = MockSearchApi();
    db = AppDatabase(NativeDatabase.memory());
    historyRepo = SearchHistoryRepository(db);
    container = ProviderContainer(
      overrides: [
        searchApiProvider.overrideWithValue(api),
        searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
        searchDebounceDurationProvider.overrideWithValue(Duration.zero),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
    addTearDown(container.listen(searchControllerProvider, (_, _) {}).close);
  });

  test('initial state has default filters and empty items', () async {
    final result = await container.read(searchControllerProvider.future);
    expect(result.query, '');
    expect(result.sortBy, SearchSortBy.relevance);
    expect(result.tags, isEmpty);
    expect(result.items, isEmpty);
    expect(result.hasMore, isFalse);
    expect(result.isLoadingMore, isFalse);
  });

  test(
    'empty keywords with no tags resets to empty items without calling API',
    () async {
      await container.read(searchControllerProvider.future);
      container.read(searchControllerProvider.notifier).search(keywords: '   ');

      final state = container.read(searchControllerProvider);
      expect(state.value!.items, isEmpty);
      verifyNever(() => api.search(keywords: any(named: 'keywords')));
      expect(await historyRepo.getRecent(), isEmpty);
    },
  );

  test(
    'non-empty keywords call API after debounce, map results, and record history',
    () async {
      when(
        () => api.search(
          keywords: any(named: 'keywords'),
          tags: any(named: 'tags'),
          sortBy: any(named: 'sortBy'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async => SearchResponse(items: [_result(1, 'Frieren')]));

      await container.read(searchControllerProvider.future);
      container
          .read(searchControllerProvider.notifier)
          .search(keywords: '  frieren  ');

      await pumpEventQueue();

      final state = container.read(searchControllerProvider);
      expect(state.value, isNotNull);
      expect(state.value!.items.single.name, 'Frieren');
      expect(state.value!.items.single.id, 1);
      expect(state.value!.hasMore, isFalse);

      verify(
        () => api.search(
          keywords: 'frieren',
          tags: null,
          sortBy: SearchSortBy.relevance,
          offset: 0,
          limit: 20,
        ),
      ).called(1);

      final history = await historyRepo.getRecent();
      expect(history.map((e) => e.query).toList(), ['frieren']);
    },
  );

  test('setSortBy updates sort and re-queries when active', () async {
    when(
      () => api.search(
        keywords: any(named: 'keywords'),
        tags: any(named: 'tags'),
        sortBy: any(named: 'sortBy'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => SearchResponse(items: [_result(1, 'Frieren')]));

    await container.read(searchControllerProvider.future);
    final notifier = container.read(searchControllerProvider.notifier);

    // Changing sort while idle does not call API.
    await notifier.setSortBy(SearchSortBy.ratingDesc);
    expect(
      container.read(searchControllerProvider).value!.sortBy,
      SearchSortBy.ratingDesc,
    );
    verifyNever(() => api.search(keywords: any(named: 'keywords')));

    // Now submit a query; uses selected sortBy.
    await notifier.submitSearch('frieren');
    verify(
      () => api.search(
        keywords: 'frieren',
        tags: null,
        sortBy: SearchSortBy.ratingDesc,
        offset: 0,
        limit: 20,
      ),
    ).called(1);

    // Changing sort again while query is active immediately re-queries.
    await notifier.setSortBy(SearchSortBy.collectionDesc);
    verify(
      () => api.search(
        keywords: 'frieren',
        tags: null,
        sortBy: SearchSortBy.collectionDesc,
        offset: 0,
        limit: 20,
      ),
    ).called(1);
  });

  test(
    'toggleTag searches even with empty keywords and clears Filters',
    () async {
      when(
        () => api.search(
          keywords: any(named: 'keywords'),
          tags: any(named: 'tags'),
          sortBy: any(named: 'sortBy'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async => SearchResponse(items: [_result(2, 'Bocchi')]));

      await container.read(searchControllerProvider.future);
      final notifier = container.read(searchControllerProvider.notifier);

      await notifier.toggleTag('日常');
      expect(container.read(searchControllerProvider).value!.tags, ['日常']);
      expect(
        container.read(searchControllerProvider).value!.items,
        hasLength(1),
      );
      verify(
        () => api.search(
          keywords: '',
          tags: ['日常'],
          sortBy: SearchSortBy.relevance,
          offset: 0,
          limit: 20,
        ),
      ).called(1);

      await notifier.toggleTag('搞笑');
      expect(container.read(searchControllerProvider).value!.tags, [
        '日常',
        '搞笑',
      ]);

      // Clear filters when query is empty returns to idle without extra API call.
      clearInteractions(api);
      await notifier.clearFilters();
      final cleared = container.read(searchControllerProvider).value!;
      expect(cleared.tags, isEmpty);
      expect(cleared.sortBy, SearchSortBy.relevance);
      expect(cleared.items, isEmpty);
      verifyNever(() => api.search(keywords: any(named: 'keywords')));
    },
  );

  test(
    'loadMore appends next page and tracks isLoadingMore / hasMore',
    () async {
      final firstPage = List.generate(
        20,
        (i) => _result(i + 1, 'Item ${i + 1}'),
      );
      final page2Completer = Completer<SearchResponse>();

      when(
        () => api.search(
          keywords: 'anime',
          tags: null,
          sortBy: SearchSortBy.relevance,
          offset: 0,
          limit: 20,
        ),
      ).thenAnswer((_) async => SearchResponse(items: firstPage));

      when(
        () => api.search(
          keywords: 'anime',
          tags: null,
          sortBy: SearchSortBy.relevance,
          offset: 20,
          limit: 20,
        ),
      ).thenAnswer((_) => page2Completer.future);

      await container.read(searchControllerProvider.future);
      final notifier = container.read(searchControllerProvider.notifier);
      await notifier.submitSearch('anime');

      final afterPage1 = container.read(searchControllerProvider).value!;
      expect(afterPage1.items, hasLength(20));
      expect(afterPage1.hasMore, isTrue);

      final loadMoreFuture = notifier.loadMore();
      expect(
        container.read(searchControllerProvider).value!.isLoadingMore,
        isTrue,
      );

      // Duplicate concurrent loadMore call is ignored.
      unawaited(notifier.loadMore());

      page2Completer.complete(SearchResponse(items: [_result(21, 'Item 21')]));
      await loadMoreFuture;

      final afterPage2 = container.read(searchControllerProvider).value!;
      expect(afterPage2.items, hasLength(21));
      expect(afterPage2.isLoadingMore, isFalse);
      expect(afterPage2.hasMore, isFalse);

      verify(
        () => api.search(
          keywords: 'anime',
          tags: null,
          sortBy: SearchSortBy.relevance,
          offset: 20,
          limit: 20,
        ),
      ).called(1);
    },
  );

  test(
    'a thrown API error surfaces as AsyncError and retry recovers',
    () async {
      var shouldFail = true;
      when(
        () => api.search(
          keywords: any(named: 'keywords'),
          tags: any(named: 'tags'),
          sortBy: any(named: 'sortBy'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async {
        if (shouldFail) throw Exception('network down');
        return SearchResponse(items: [_result(9, 'Recovered')]);
      });

      await container.read(searchControllerProvider.future);
      final notifier = container.read(searchControllerProvider.notifier);
      notifier.search(keywords: 'frieren');

      await pumpEventQueue();

      expect(container.read(searchControllerProvider).hasError, isTrue);

      shouldFail = false;
      await notifier.retry();

      final recovered = container.read(searchControllerProvider).value!;
      expect(recovered.items.single.name, 'Recovered');
    },
  );
}
