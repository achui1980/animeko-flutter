import 'dart:async';

import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_history_repository.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:animeko_flutter/domain/search/search_controller.dart';
import 'package:animeko_flutter/domain/subject_card.dart';
import 'package:animeko_flutter/ui/common/anime_list_item.dart';
import 'package:animeko_flutter/ui/common/empty_view.dart';
import 'package:animeko_flutter/ui/search/search_screen.dart';
import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _MockSearchApi extends Mock implements SearchApi {}

class _FakeSearchController extends SearchController {
  _FakeSearchController(this._initial);
  final SearchState _initial;

  @override
  Future<SearchState> build() async => _initial;
}

class _InMemorySearchHistoryRepository implements SearchHistoryRepository {
  final List<SearchHistoryEntry> _entries = [];
  final _updates = StreamController<List<SearchHistoryEntry>>.broadcast(
    sync: true,
  );
  int _nextId = 1;

  void _emit() {
    if (!_updates.isClosed) {
      _updates.add(List.unmodifiable(_entries));
    }
  }

  @override
  Stream<List<SearchHistoryEntry>> watchRecent({
    int limit = maxSearchHistoryEntries,
  }) {
    return Stream<List<SearchHistoryEntry>>.multi((controller) {
      controller.add(List.unmodifiable(_entries.take(limit)));
      final sub = _updates.stream.listen(
        (items) => controller.add(List.unmodifiable(items.take(limit))),
      );
      controller.onCancel = sub.cancel;
    });
  }

  @override
  Future<List<SearchHistoryEntry>> getRecent({
    int limit = maxSearchHistoryEntries,
  }) async => List.unmodifiable(_entries.take(limit));

  @override
  Future<void> record(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    _entries.removeWhere((e) => e.query == trimmed);
    _entries.insert(
      0,
      SearchHistoryEntry(
        id: _nextId++,
        query: trimmed,
        searchedAt: DateTime.now(),
      ),
    );
    if (_entries.length > maxSearchHistoryEntries) {
      _entries.removeRange(maxSearchHistoryEntries, _entries.length);
    }
    _emit();
  }

  @override
  Future<void> deleteById(int id) async {
    _entries.removeWhere((e) => e.id == id);
    _emit();
  }

  @override
  Future<void> deleteQuery(String query) async {
    final trimmed = query.trim();
    _entries.removeWhere((e) => e.query == trimmed);
    _emit();
  }

  @override
  Future<void> clearAll() async {
    _entries.clear();
    _emit();
  }
}

SubjectSearchResult _apiItem(int id, String name) => SubjectSearchResult(
  id: id,
  name: name,
  nameCn: '$name CN',
  imageLarge: 'https://example.com/$id.jpg',
  airDate: '2024-01-01',
  tags: const [SubjectTag(name: 'Action', count: 10)],
);

Widget _wrapWithState(
  SearchState state, {
  List<SearchHistoryEntry> history = const [],
}) {
  return ProviderScope(
    overrides: [
      searchControllerProvider.overrideWith(() => _FakeSearchController(state)),
      recentSearchHistoryProvider.overrideWith(
        (_) => Stream<List<SearchHistoryEntry>>.value(history),
      ),
    ],
    child: const MaterialApp(home: SearchScreen()),
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(SearchSortBy.relevance);
  });

  testWidgets('changing initial tag preserves the query and searches once', (
    tester,
  ) async {
    final api = _MockSearchApi();
    final history = _InMemorySearchHistoryRepository();
    when(
      () => api.search(
        keywords: any(named: 'keywords'),
        tags: any(named: 'tags'),
        sortBy: any(named: 'sortBy'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => SearchResponse(items: []));
    Widget screen(String tag) => ProviderScope(
      overrides: [
        searchApiProvider.overrideWithValue(api),
        searchHistoryRepositoryProvider.overrideWithValue(history),
        searchDebounceDurationProvider.overrideWithValue(Duration.zero),
      ],
      child: MaterialApp(home: SearchScreen(initialTag: tag)),
    );
    await tester.pumpWidget(screen('奇幻'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Frieren');
    await tester.pumpAndSettle();
    clearInteractions(api);
    await tester.pumpWidget(screen('科幻'));
    await tester.pumpAndSettle();
    verify(
      () => api.search(
        keywords: 'Frieren',
        tags: ['科幻'],
        sortBy: SearchSortBy.relevance,
        offset: 0,
        limit: 20,
      ),
    ).called(1);
    verifyNoMoreInteractions(api);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'Frieren',
    );
  });

  testWidgets('shows search results as AnimeListItem', (tester) async {
    const results = [
      SubjectCard(
        id: 1,
        name: 'Foo',
        nameCn: 'Foo CN',
        imageUrl: 'https://example.com/1.png',
        tags: ['Action', 'Comedy'],
      ),
    ];
    await tester.pumpWidget(
      _wrapWithState(const SearchState(query: 'Foo', items: results)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AnimeListItem), findsOneWidget);
    expect(find.text('Foo CN'), findsOneWidget);
    expect(find.text('Action, Comedy'), findsOneWidget);
  });

  testWidgets('shows EmptyView when there are no results', (tester) async {
    await tester.pumpWidget(
      _wrapWithState(const SearchState(query: 'nonexistent', items: [])),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyView), findsOneWidget);
    expect(find.text('没有找到相关番剧，换个关键词试试'), findsOneWidget);
  });

  testWidgets('AppBar shows collection action and localized search hint', (
    tester,
  ) async {
    await tester.pumpWidget(_wrapWithState(const SearchState()));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.history), findsOneWidget);
    expect(find.text('搜索番剧名称、标签或原名...'), findsOneWidget);
  });

  testWidgets('shows localized error message on search failure', (
    tester,
  ) async {
    final api = _MockSearchApi();
    final historyRepo = _InMemorySearchHistoryRepository();

    when(
      () => api.search(
        keywords: any(named: 'keywords'),
        tags: any(named: 'tags'),
        sortBy: any(named: 'sortBy'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenThrow(Exception('boom'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchApiProvider.overrideWithValue(api),
          searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
          searchDebounceDurationProvider.overrideWithValue(Duration.zero),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'frieren');
    await tester.pumpAndSettle();

    expect(find.textContaining('搜索失败：'), findsOneWidget);
    expect(find.textContaining('Search failed'), findsNothing);
  });

  testWidgets('clear button clears text field and resets results', (
    tester,
  ) async {
    final api = _MockSearchApi();
    final historyRepo = _InMemorySearchHistoryRepository();

    when(
      () => api.search(
        keywords: any(named: 'keywords'),
        tags: any(named: 'tags'),
        sortBy: any(named: 'sortBy'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => SearchResponse(items: [_apiItem(1, 'Frieren')]));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchApiProvider.overrideWithValue(api),
          searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
          searchDebounceDurationProvider.overrideWithValue(Duration.zero),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final appBarClear = find.descendant(
      of: find.byType(AppBar),
      matching: find.byIcon(Icons.clear),
    );
    expect(appBarClear, findsNothing);

    await tester.enterText(find.byType(TextField).first, 'frieren');
    await tester.pumpAndSettle();

    expect(find.text('Frieren CN'), findsOneWidget);
    expect(appBarClear, findsOneWidget);

    await tester.tap(appBarClear);
    await tester.pumpAndSettle();

    expect(find.text('Frieren CN'), findsNothing);
    expect(appBarClear, findsNothing);
  });

  testWidgets(
    'shows recent search history when idle, taps chip to search, deletes single & clears all',
    (tester) async {
      final api = _MockSearchApi();
      final historyRepo = _InMemorySearchHistoryRepository();

      await historyRepo.record('迷宫饭');
      await historyRepo.record('芙莉莲');

      when(
        () => api.search(
          keywords: any(named: 'keywords'),
          tags: any(named: 'tags'),
          sortBy: any(named: 'sortBy'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer(
        (_) async => SearchResponse(items: [_apiItem(1, 'Frieren')]),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchApiProvider.overrideWithValue(api),
            searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
            searchDebounceDurationProvider.overrideWithValue(Duration.zero),
          ],
          child: const MaterialApp(home: SearchScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('最近搜索'), findsOneWidget);
      expect(find.text('芙莉莲'), findsOneWidget);
      expect(find.text('迷宫饭'), findsOneWidget);

      // Delete one history entry ('迷宫饭') via its chip delete icon.
      final dungeonChip = find.ancestor(
        of: find.text('迷宫饭'),
        matching: find.byType(InputChip),
      );
      final deleteButtons = find.descendant(
        of: dungeonChip,
        matching: find.byIcon(Icons.cancel),
      );
      if (deleteButtons.evaluate().isNotEmpty) {
        await tester.tap(deleteButtons.first);
      } else {
        final chipWidget = tester.widget<InputChip>(dungeonChip);
        chipWidget.onDeleted!();
      }
      await tester.pumpAndSettle();
      expect(find.text('迷宫饭'), findsNothing);
      expect(find.text('芙莉莲'), findsOneWidget);

      // Tap remaining history chip ('芙莉莲') to search immediately.
      await tester.tap(find.text('芙莉莲'));
      await tester.pumpAndSettle();

      expect(find.text('Frieren CN'), findsOneWidget);

      // Clear query to return to idle and verify '清空历史' wipes remaining history.
      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byIcon(Icons.clear),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('清空历史'), findsOneWidget);
      await tester.tap(find.text('清空历史'));
      await tester.pumpAndSettle();

      expect(find.text('最近搜索'), findsNothing);
    },
  );

  testWidgets('supports selecting sort options and preset/custom tags', (
    tester,
  ) async {
    final api = _MockSearchApi();
    final historyRepo = _InMemorySearchHistoryRepository();

    when(
      () => api.search(
        keywords: any(named: 'keywords'),
        tags: any(named: 'tags'),
        sortBy: any(named: 'sortBy'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => SearchResponse(items: [_apiItem(1, 'Result')]));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchApiProvider.overrideWithValue(api),
          searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
          searchDebounceDurationProvider.overrideWithValue(Duration.zero),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Tap preset tag 'TV'.
    await tester.tap(find.widgetWithText(FilterChip, 'TV'));
    await tester.pumpAndSettle();

    verify(
      () => api.search(
        keywords: '',
        tags: ['TV'],
        sortBy: SearchSortBy.relevance,
        offset: 0,
        limit: 20,
      ),
    ).called(1);

    // Open sort selector and pick '评分最高'.
    await tester.tap(find.byKey(const ValueKey('search_sort_selector')));
    await tester.pumpAndSettle();
    expect(find.text('评分最高'), findsOneWidget);
    expect(find.text('排名最高'), findsOneWidget);
    expect(find.text('最新开播'), findsOneWidget);
    expect(find.text('最早开播'), findsOneWidget);
    expect(find.text('最多收藏'), findsOneWidget);
    await tester.tap(find.text('评分最高').last);
    await tester.pumpAndSettle();

    verify(
      () => api.search(
        keywords: '',
        tags: ['TV'],
        sortBy: SearchSortBy.ratingDesc,
        offset: 0,
        limit: 20,
      ),
    ).called(1);

    // Add a custom tag via the '自定义标签' chip.
    await tester.ensureVisible(find.byKey(const ValueKey('add_custom_tag')));
    await tester.tap(find.byKey(const ValueKey('add_custom_tag')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('custom_tag_input')),
      '百合',
    );
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();

    verify(
      () => api.search(
        keywords: '',
        tags: ['TV', '百合'],
        sortBy: SearchSortBy.ratingDesc,
        offset: 0,
        limit: 20,
      ),
    ).called(1);
  });

  testWidgets('scrolling to bottom triggers loadMore and appends next page', (
    tester,
  ) async {
    final api = _MockSearchApi();
    final historyRepo = _InMemorySearchHistoryRepository();

    final firstPage = List.generate(
      20,
      (i) => _apiItem(i + 1, 'Show ${i + 1}'),
    );
    final page2Completer = Completer<SearchResponse>();

    when(
      () => api.search(
        keywords: 'show',
        tags: null,
        sortBy: SearchSortBy.relevance,
        offset: 0,
        limit: 20,
      ),
    ).thenAnswer((_) async => SearchResponse(items: firstPage));

    when(
      () => api.search(
        keywords: 'show',
        tags: null,
        sortBy: SearchSortBy.relevance,
        offset: 20,
        limit: 20,
      ),
    ).thenAnswer((_) => page2Completer.future);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchApiProvider.overrideWithValue(api),
          searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
          searchDebounceDurationProvider.overrideWithValue(Duration.zero),
        ],
        child: const MaterialApp(home: SearchScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'show');
    await tester.pumpAndSettle();

    // Drag up repeatedly to reach bottom of the 20-item list.
    await tester.drag(find.byType(ListView).last, const Offset(0, -3500));
    await tester.pump();

    // Bottom loading indicator is visible while page 2 is in flight.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    page2Completer.complete(SearchResponse(items: [_apiItem(21, 'Show 21')]));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('Show 21 CN'), findsOneWidget);
  });

  testWidgets(
    'idle view renders Season Guide and Bangumi Rankings shortcuts that navigate properly',
    (tester) async {
      final historyRepo = _InMemorySearchHistoryRepository();
      String? lastLocation;

      final router = GoRouter(
        initialLocation: '/search',
        routes: [
          GoRoute(path: '/search', builder: (_, _) => const SearchScreen()),
          GoRoute(
            path: '/schedule',
            builder: (_, state) {
              lastLocation = state.uri.toString();
              return const Scaffold(body: Text('SeasonStub'));
            },
          ),
          GoRoute(
            path: '/rankings',
            builder: (_, state) {
              lastLocation = state.uri.toString();
              return Scaffold(
                appBar: AppBar(),
                body: const Text('RankingsStub'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchControllerProvider.overrideWith(
              () => _FakeSearchController(const SearchState()),
            ),
            searchHistoryRepositoryProvider.overrideWithValue(historyRepo),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      final seasonShortcut = find.byKey(const Key('search-shortcut-season'));
      final rankingsShortcut = find.byKey(
        const Key('search-shortcut-rankings'),
      );
      expect(seasonShortcut, findsOneWidget);
      expect(rankingsShortcut, findsOneWidget);
      expect(find.text('季度新番'), findsOneWidget);
      expect(find.text('Bangumi 排行榜'), findsOneWidget);

      await tester.tap(rankingsShortcut);
      await tester.pumpAndSettle();
      expect(lastLocation, '/rankings');
      expect(find.text('RankingsStub'), findsOneWidget);

      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(seasonShortcut);
      await tester.pumpAndSettle();
      expect(lastLocation, '/schedule?tab=season');
      expect(find.text('SeasonStub'), findsOneWidget);
    },
  );
}
