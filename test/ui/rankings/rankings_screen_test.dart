import 'dart:async';

import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:animeko_flutter/domain/rankings/rankings_controller.dart';
import 'package:animeko_flutter/ui/rankings/rankings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _MockSearchApi extends Mock implements SearchApi {}

SubjectSearchResult _subject(
  int id, {
  String? name,
  String? nameCn,
  String score = '8.9',
  String airDate = '2026-04-05',
  List<String> tags = const ['TV', '奇幻', '冒险'],
}) {
  return SubjectSearchResult(
    id: id,
    name: name ?? 'Original $id',
    nameCn: nameCn ?? '番剧 $id',
    imageLarge: 'https://example.com/cover_$id.jpg',
    airDate: airDate,
    tags: [for (final t in tags) SubjectTag(name: t, count: 50)],
    score: score,
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(SearchSortBy.rankAsc);
  });

  testWidgets(
    'renders Bangumi 动画排行榜 with #1/#2/#3/#4 medal badges, titles, scores, and filters',
    (tester) async {
      final api = _MockSearchApi();
      when(
        () => api.search(
          keywords: any(named: 'keywords'),
          tags: any(named: 'tags'),
          airDates: any(named: 'airDates'),
          ranks: any(named: 'ranks'),
          ratings: any(named: 'ratings'),
          sortBy: any(named: 'sortBy'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer(
        (_) async => SearchResponse(
          items: [
            _subject(
              101,
              name: 'Sousou no Frieren',
              nameCn: '葬送的芙莉莲',
              score: '9.1',
            ),
            _subject(102, name: 'Steins;Gate', nameCn: '命运石之门', score: '9.0'),
            _subject(103, name: 'Cowboy Bebop', nameCn: '星际牛仔', score: '8.9'),
            _subject(104, name: 'Dungeon Meshi', nameCn: '迷宫饭', score: '8.5'),
          ],
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchApiProvider.overrideWithValue(api),
            rankingsNowClockProvider.overrideWithValue(
              () => DateTime(2026, 12, 22),
            ),
          ],
          child: const MaterialApp(home: RankingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bangumi 动画排行榜'), findsOneWidget);
      expect(find.byKey(const Key('rank-badge-1')), findsOneWidget);
      expect(find.byKey(const Key('rank-badge-2')), findsOneWidget);
      expect(find.byKey(const Key('rank-badge-3')), findsOneWidget);
      expect(find.byKey(const Key('rank-badge-4')), findsOneWidget);

      expect(find.text('葬送的芙莉莲'), findsOneWidget);
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('9.1'), findsOneWidget);
      expect(find.text('命运石之门'), findsOneWidget);
      expect(find.text('星际牛仔'), findsOneWidget);
    },
  );

  testWidgets(
    'selecting year, tag, sort toggle, and AppBar 刷新 re-queries RankingsController',
    (tester) async {
      final api = _MockSearchApi();
      when(
        () => api.search(
          keywords: any(named: 'keywords'),
          tags: any(named: 'tags'),
          airDates: any(named: 'airDates'),
          ranks: any(named: 'ranks'),
          ratings: any(named: 'ratings'),
          sortBy: any(named: 'sortBy'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async => SearchResponse(items: [_subject(1)]));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            searchApiProvider.overrideWithValue(api),
            rankingsNowClockProvider.overrideWithValue(
              () => DateTime(2026, 12, 22),
            ),
          ],
          child: const MaterialApp(home: RankingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      clearInteractions(api);

      // Select year 2025.
      await tester.tap(find.byKey(const Key('rankings-year-2025')));
      await tester.pumpAndSettle();

      verify(
        () => api.search(
          keywords: '',
          tags: null,
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          ranks: const ['>=1'],
          sortBy: SearchSortBy.rankAsc,
          offset: 0,
          limit: rankingsPageSize,
        ),
      ).called(1);

      // Select tag 'TV'.
      await tester.tap(find.byKey(const Key('rankings-tag-TV')));
      await tester.pumpAndSettle();

      verify(
        () => api.search(
          keywords: '',
          tags: const ['TV'],
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          ranks: const ['>=1'],
          sortBy: SearchSortBy.rankAsc,
          offset: 0,
          limit: rankingsPageSize,
        ),
      ).called(1);

      // Switch sort to '热门收藏' (collectionDesc -> ranks is null).
      await tester.tap(find.text('热门收藏'));
      await tester.pumpAndSettle();

      verify(
        () => api.search(
          keywords: '',
          tags: const ['TV'],
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          ranks: null,
          sortBy: SearchSortBy.collectionDesc,
          offset: 0,
          limit: rankingsPageSize,
        ),
      ).called(1);

      // Tap AppBar refresh button.
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();

      verify(
        () => api.search(
          keywords: '',
          tags: const ['TV'],
          airDates: const ['>=2025-01-01', '<2026-01-01'],
          ranks: null,
          sortBy: SearchSortBy.collectionDesc,
          offset: 0,
          limit: rankingsPageSize,
        ),
      ).called(1);
    },
  );

  testWidgets('tapping a ranked item pushes /subject/:id with cover extra', (
    tester,
  ) async {
    final api = _MockSearchApi();
    when(
      () => api.search(
        keywords: any(named: 'keywords'),
        tags: any(named: 'tags'),
        airDates: any(named: 'airDates'),
        ranks: any(named: 'ranks'),
        ratings: any(named: 'ratings'),
        sortBy: any(named: 'sortBy'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer(
      (_) async => SearchResponse(items: [_subject(777, nameCn: '葬送的芙莉莲')]),
    );

    Object? capturedExtra;
    String? capturedId;
    final router = GoRouter(
      initialLocation: '/rankings',
      routes: [
        GoRoute(path: '/rankings', builder: (_, _) => const RankingsScreen()),
        GoRoute(
          path: '/subject/:subjectId',
          builder: (_, state) {
            capturedId = state.pathParameters['subjectId'];
            capturedExtra = state.extra;
            return const Scaffold(body: Text('Subject Detail Stub'));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [searchApiProvider.overrideWithValue(api)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('葬送的芙莉莲'));
    await tester.pumpAndSettle();

    expect(find.text('Subject Detail Stub'), findsOneWidget);
    expect(capturedId, '777');
    expect(capturedExtra, 'https://example.com/cover_777.jpg');
  });

  testWidgets('scrolling near bottom triggers loadMore and appends items', (
    tester,
  ) async {
    final api = _MockSearchApi();
    final page2 = Completer<SearchResponse>();

    when(
      () => api.search(
        keywords: '',
        tags: null,
        airDates: null,
        ranks: const ['>=1'],
        sortBy: SearchSortBy.rankAsc,
        offset: 0,
        limit: rankingsPageSize,
      ),
    ).thenAnswer(
      (_) async => SearchResponse(
        items: [for (var i = 1; i <= rankingsPageSize; i++) _subject(i)],
      ),
    );

    when(
      () => api.search(
        keywords: '',
        tags: null,
        airDates: null,
        ranks: const ['>=1'],
        sortBy: SearchSortBy.rankAsc,
        offset: rankingsPageSize,
        limit: rankingsPageSize,
      ),
    ).thenAnswer((_) => page2.future);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [searchApiProvider.overrideWithValue(api)],
        child: const MaterialApp(home: RankingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('rankings-list')),
      const Offset(0, -4000),
    );
    await tester.pump();

    page2.complete(SearchResponse(items: [_subject(21, nameCn: '第21名番剧')]));
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(const Key('rankings-list')),
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();

    expect(find.text('第21名番剧'), findsOneWidget);
    expect(find.byKey(const Key('rank-badge-21')), findsOneWidget);
  });
}
