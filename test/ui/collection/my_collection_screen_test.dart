import 'dart:async';

import 'package:animeko_flutter/data/play/last_played_episode_storage.dart';
import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/data/subject/collection_type.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/domain/subject/my_collections_controller.dart';
import 'package:animeko_flutter/domain/subject/subject_episode_progress_controller.dart';
import 'package:animeko_flutter/domain/subject/watching_collection_progress_controller.dart';
import 'package:animeko_flutter/ui/collection/my_collection_screen.dart';
import 'package:animeko_flutter/ui/collection/watch_history_view.dart';
import 'package:animeko_flutter/ui/collection/watching_progress_widgets.dart';
import 'package:animeko_flutter/ui/common/anime_cover_card.dart';
import 'package:animeko_flutter/ui/common/anime_list_item.dart';
import 'package:animeko_flutter/ui/common/empty_view.dart';
import 'package:animeko_flutter/ui/common/login_prompt_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockSubjectApi extends Mock implements SubjectApi {}

class _FakeMyCollectionsController extends MyCollectionsController {
  _FakeMyCollectionsController(this._page);

  final MyCollectionsPage _page;

  @override
  Future<MyCollectionsPage> build({required CollectionType? type}) async =>
      _page;
}

class _FakeEpisodeProgressController extends SubjectEpisodeProgressController {
  _FakeEpisodeProgressController(this._statuses);

  final Map<int, EpisodeWatchStatus> _statuses;

  @override
  Future<Map<int, EpisodeWatchStatus>> build(int subjectId) async => _statuses;
}

class _FakeSubjectEpisodesController extends SubjectEpisodesController {
  _FakeSubjectEpisodesController(this._loader);

  final Future<List<MergedEpisode>> Function() _loader;

  @override
  Future<List<MergedEpisode>> build({
    required int subjectId,
    required String subjectName,
  }) => _loader();
}

class _FakeMediaEpisode implements MediaEpisode {
  const _FakeMediaEpisode({required this.sourceId, required this.title});

  @override
  final String sourceId;

  @override
  final String title;
}

/// This screen's guest-vs-logged-in split is covered separately below;
/// the collection-list-rendering tests all assume an already-logged-in
/// user, matching their original intent before that split existed.
class _FakeAuthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated('user-1');
}

class _FakeUnauthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthUnauthenticated();
}

SubjectEpisode _ep(int id, int num, String airdate) => SubjectEpisode(
  episodeId: id,
  sort: num,
  ep: '$num',
  type: 'MAIN',
  name: 'Episode $num',
  nameCn: '第$num话',
  airdate: airdate,
);

SubjectDetail _detail(int id, String nameCn, List<SubjectEpisode> episodes) =>
    SubjectDetail(
      id: id,
      name: nameCn,
      nameCn: nameCn,
      summary: '',
      airDate: '',
      tags: const [],
      selfRating: const SelfRating(score: 0, tags: [], isPrivate: false),
      episodes: episodes,
    );

Widget _wrap(
  MyCollectionsPage page, {
  SubjectApi? subjectApi,
  CollectionType initialType = CollectionType.doing,
}) {
  final api = subjectApi ?? MockSubjectApi();
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(() => _FakeAuthenticatedController()),
      myCollectionsControllerProvider.overrideWith2(
        (type) => _FakeMyCollectionsController(page),
      ),
      subjectApiProvider.overrideWithValue(api),
    ],
    child: MaterialApp(home: MyCollectionScreen(initialType: initialType)),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    invalidateWatchingProgressCache();
  });

  group('MyCollectionScreen', () {
    testWidgets(
      'shows WatchingCollectionListCard on doing tab and plain AnimeListItem on other tabs',
      (tester) async {
        const page = MyCollectionsPage(
          items: [
            MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
            MyCollectionSubject(subjectId: 2, name: 'Bar', nameCn: 'Bar CN'),
          ],
          hasMore: false,
        );

        await tester.pumpWidget(_wrap(page));
        await tester.pump();

        expect(find.byType(WatchingCollectionListCard), findsNWidgets(2));
        expect(find.text('Foo CN'), findsOneWidget);
        expect(find.text('Bar CN'), findsOneWidget);

        await tester.pumpWidget(_wrap(page, initialType: CollectionType.wish));
        await tester.pump();

        expect(find.byType(AnimeListItem), findsNWidgets(2));
        expect(find.byType(WatchingCollectionListCard), findsNothing);
      },
    );

    testWidgets('shows EmptyView when there are no items', (tester) async {
      const page = MyCollectionsPage(items: [], hasMore: false);

      await tester.pumpWidget(_wrap(page));
      await tester.pump();

      expect(find.byType(EmptyView), findsOneWidget);
    });

    testWidgets('tapping the edit icon shows a status menu on each item', (
      tester,
    ) async {
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page));
      await tester.pump();

      expect(find.byType(PopupMenuButton<String>), findsNothing);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();

      expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    });

    testWidgets('selecting a new status in edit mode calls updateCollection', (
      tester,
    ) async {
      final api = MockSubjectApi();
      when(
        () => api.updateCollection(
          any(),
          collectionType: any(named: 'collectionType'),
        ),
      ).thenAnswer((_) async {});
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page, subjectApi: api));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('看过').last);
      await tester.pumpAndSettle();

      verify(
        () => api.updateCollection(1, collectionType: CollectionType.done),
      ).called(1);
    });

    testWidgets('selecting 移除收藏 in edit mode calls deleteCollection', (
      tester,
    ) async {
      final api = MockSubjectApi();
      when(() => api.deleteCollection(any())).thenAnswer((_) async {});
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page, subjectApi: api));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      final removeItem = find.text('移除收藏', skipOffstage: false);
      await tester.ensureVisible(removeItem);
      await tester.pump();
      await tester.tap(removeItem);
      await tester.pumpAndSettle();

      verify(() => api.deleteCollection(1)).called(1);
    });

    testWidgets(
      'guest (unauthenticated) sees a login prompt instead of the list',
      (tester) async {
        const page = MyCollectionsPage(
          items: [
            MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
          ],
          hasMore: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeUnauthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2(
                (type) => _FakeMyCollectionsController(page),
              ),
            ],
            child: const MaterialApp(home: MyCollectionScreen()),
          ),
        );
        await tester.pump();

        expect(find.byType(LoginPromptView), findsOneWidget);
        expect(find.byType(WatchingCollectionListCard), findsNothing);
        expect(find.byType(AnimeListItem), findsNothing);
        expect(find.byIcon(Icons.edit), findsNothing);
      },
    );

    testWidgets(
      'defaults to CollectionType.doing and supports initialType override',
      (tester) async {
        CollectionType? requestedType;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2((type) {
                requestedType = type;
                return _FakeMyCollectionsController(
                  const MyCollectionsPage(items: [], hasMore: false),
                );
              }),
            ],
            child: const MaterialApp(home: MyCollectionScreen()),
          ),
        );
        await tester.pump();
        expect(requestedType, CollectionType.doing);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2((type) {
                requestedType = type;
                return _FakeMyCollectionsController(
                  const MyCollectionsPage(items: [], hasMore: false),
                );
              }),
            ],
            child: const MaterialApp(
              home: MyCollectionScreen(initialType: CollectionType.wish),
            ),
          ),
        );
        await tester.pump();
        expect(requestedType, CollectionType.wish);
      },
    );

    testWidgets('shows Chinese SnackBar when status update fails', (
      tester,
    ) async {
      final api = MockSubjectApi();
      when(
        () => api.updateCollection(
          any(),
          collectionType: any(named: 'collectionType'),
        ),
      ).thenThrow(Exception('boom'));
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page, subjectApi: api));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('看过').last);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('失败'), findsOneWidget);
    });

    testWidgets(
      'filters items by keyword in real time and toggles between list and poster grid views',
      (tester) async {
        const page = MyCollectionsPage(
          items: [
            MyCollectionSubject(
              subjectId: 1,
              name: 'Sousou no Frieren',
              nameCn: '葬送的芙莉莲',
            ),
            MyCollectionSubject(
              subjectId: 2,
              name: 'Dungeon Meshi',
              nameCn: '迷宫饭',
            ),
          ],
          hasMore: false,
        );

        await tester.pumpWidget(_wrap(page));
        await tester.pump();

        expect(find.byType(WatchingCollectionListCard), findsNWidgets(2));
        expect(find.byType(AnimeCoverCard), findsNothing);

        // Filter by keyword
        await tester.enterText(
          find.byKey(const Key('collection_search_field')),
          '芙莉莲',
        );
        await tester.pump();
        expect(find.byType(WatchingCollectionListCard), findsOneWidget);
        expect(find.text('葬送的芙莉莲'), findsOneWidget);
        expect(find.text('迷宫饭'), findsNothing);

        // Clear search
        await tester.enterText(
          find.byKey(const Key('collection_search_field')),
          '',
        );
        await tester.pump();
        expect(find.byType(WatchingCollectionListCard), findsNWidgets(2));

        // Toggle to poster grid view
        await tester.tap(find.byKey(const Key('collection_view_toggle')));
        await tester.pump();
        expect(find.byType(AnimeCoverCard), findsNWidgets(2));
        expect(find.byType(WatchingCollectionListCard), findsNothing);
      },
    );

    testWidgets('tapping 历史 tab displays WatchHistoryView', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final storage = WatchHistoryStorage(prefs);
      await storage.upsert(
        WatchHistoryEntry(
          subjectId: 88,
          subjectName: '孤独摇滚',
          episodeTitle: '第08话',
          sourceId: 'mikan',
          positionMs: 600000,
          durationMs: 1200000,
          updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthenticatedController(),
            ),
            myCollectionsControllerProvider.overrideWith2(
              (type) => _FakeMyCollectionsController(
                const MyCollectionsPage(items: [], hasMore: false),
              ),
            ),
            watchHistoryStorageProvider.overrideWith((ref) async => storage),
          ],
          child: const MaterialApp(home: MyCollectionScreen()),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();

      expect(find.byType(WatchHistoryView), findsOneWidget);
      expect(find.text('孤独摇滚'), findsOneWidget);
      expect(find.textContaining('50%'), findsOneWidget);
    });

    testWidgets(
      'renders progress bar, unwatched badge, and quick-resume button in both list and grid modes on doing tab',
      (tester) async {
        final api = MockSubjectApi();
        when(() => api.getSubject(1)).thenAnswer(
          (_) async => _detail(1, '葬送的芙莉莲', [
            _ep(101, 1, '2026-10-01'),
            _ep(102, 2, '2026-10-08'),
            _ep(103, 3, '2026-10-15'),
            _ep(104, 4, '2026-10-22'),
            _ep(105, 5, '2026-12-30'), // unaired
          ]),
        );
        when(() => api.getSubject(2)).thenAnswer(
          (_) async => _detail(2, '已追平番剧', [
            _ep(201, 1, '2026-10-01'),
            _ep(202, 2, '2026-10-08'),
          ]),
        );

        const page = MyCollectionsPage(
          items: [
            MyCollectionSubject(
              subjectId: 1,
              name: 'Frieren',
              nameCn: '葬送的芙莉莲',
            ),
            MyCollectionSubject(
              subjectId: 2,
              name: 'CaughtUp',
              nameCn: '已追平番剧',
            ),
          ],
          hasMore: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2(
                (type) => _FakeMyCollectionsController(page),
              ),
              subjectApiProvider.overrideWithValue(api),
              watchingProgressNowProvider.overrideWithValue(
                () => DateTime(2026, 12, 22),
              ),
              subjectEpisodeProgressControllerProvider(1).overrideWith(
                () => _FakeEpisodeProgressController({
                  101: EpisodeWatchStatus.watched,
                  102: EpisodeWatchStatus.watched,
                }),
              ),
              subjectEpisodeProgressControllerProvider(2).overrideWith(
                () => _FakeEpisodeProgressController({
                  201: EpisodeWatchStatus.watched,
                  202: EpisodeWatchStatus.watched,
                }),
              ),
            ],
            child: const MaterialApp(home: MyCollectionScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Item 1: 2 watched / 5 total, 4 aired -> unwatchedAiredCount = 2, next = EP.03
        expect(find.byType(LinearProgressIndicator), findsNWidgets(2));
        expect(find.text('已看 2 / 5 话'), findsOneWidget);
        expect(find.byKey(const Key('unwatched-badge-1')), findsOneWidget);
        expect(find.text('未看 2 话'), findsOneWidget);
        expect(find.byKey(const Key('quick-resume-1')), findsOneWidget);
        expect(find.text('续播 EP.03'), findsOneWidget);

        // Item 2: caught up -> no unwatched badge, no quick resume (no lastPlayed either)
        expect(find.text('已看 2 / 2 话'), findsOneWidget);
        expect(find.byKey(const Key('unwatched-badge-2')), findsNothing);
        expect(find.byKey(const Key('quick-resume-2')), findsNothing);

        // Toggle to grid mode and verify grid overlays
        await tester.tap(find.byKey(const Key('collection_view_toggle')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('unwatched-badge-1')), findsOneWidget);
        expect(find.text('2/5'), findsOneWidget);
        expect(find.byKey(const Key('quick-resume-1')), findsOneWidget);
        expect(find.byKey(const Key('unwatched-badge-2')), findsNothing);
        expect(find.text('2/2'), findsOneWidget);
      },
    );

    testWidgets(
      '1-tap quick resume prefers WatchHistoryEntry sourceId, prevents double-taps, and pushes player route',
      (tester) async {
        final prefs = await SharedPreferences.getInstance();
        final historyStorage = WatchHistoryStorage(prefs);
        final lastPlayedStorage = LastPlayedEpisodeStorage(prefs);
        await historyStorage.upsert(
          WatchHistoryEntry(
            subjectId: 1,
            subjectName: '葬送的芙莉莲',
            episodeTitle: '第01集',
            sourceId: 'preferred-src',
            bangumiEpisodeId: 101,
            positionMs: 1200000,
            durationMs: 1200000,
            updatedAtMillis: DateTime(2026, 12, 20).millisecondsSinceEpoch,
          ),
        );

        final api = MockSubjectApi();
        when(() => api.getSubject(1)).thenAnswer(
          (_) async => _detail(1, '葬送的芙莉莲', [
            _ep(101, 1, '2026-10-01'),
            _ep(102, 2, '2026-10-08'),
          ]),
        );

        const fallbackEp = MergedEpisode(
          episode: _FakeMediaEpisode(sourceId: 'other-src', title: '第02集'),
          sourceId: 'other-src',
        );
        const preferredEp = MergedEpisode(
          episode: _FakeMediaEpisode(sourceId: 'preferred-src', title: '第02集'),
          sourceId: 'preferred-src',
        );

        final episodesCompleter = Completer<List<MergedEpisode>>();
        var fetchCount = 0;
        String? pushedName;
        Object? pushedExtra;

        final router = GoRouter(
          initialLocation: '/collections',
          routes: [
            GoRoute(
              path: '/collections',
              builder: (_, _) => const MyCollectionScreen(),
            ),
            GoRoute(
              path: '/subject/:subjectId/play',
              builder: (_, state) {
                pushedName = state.uri.queryParameters['name'];
                pushedExtra = state.extra;
                return const Scaffold(body: Text('PLAYER_SCREEN'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2(
                (type) => _FakeMyCollectionsController(
                  const MyCollectionsPage(
                    items: [
                      MyCollectionSubject(
                        subjectId: 1,
                        name: 'Frieren',
                        nameCn: '葬送的芙莉莲',
                      ),
                    ],
                    hasMore: false,
                  ),
                ),
              ),
              subjectApiProvider.overrideWithValue(api),
              watchingProgressNowProvider.overrideWithValue(
                () => DateTime(2026, 12, 22),
              ),
              watchHistoryStorageProvider.overrideWith(
                (ref) async => historyStorage,
              ),
              lastPlayedEpisodeStorageProvider.overrideWith(
                (ref) async => lastPlayedStorage,
              ),
              subjectEpisodeProgressControllerProvider(1).overrideWith(
                () => _FakeEpisodeProgressController({
                  101: EpisodeWatchStatus.watched,
                }),
              ),
              subjectEpisodesControllerProvider.overrideWith2(
                (arg) => _FakeSubjectEpisodesController(() {
                  fetchCount++;
                  return episodesCompleter.future;
                }),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Tap twice while episode sources are still resolving -> single action
        await tester.tap(find.byKey(const Key('quick-resume-1')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('quick-resume-1')));
        await tester.pump();

        expect(fetchCount, 1);

        episodesCompleter.complete([fallbackEp, preferredEp]);
        await tester.pumpAndSettle();

        expect(find.text('PLAYER_SCREEN'), findsOneWidget);
        expect(pushedName, '葬送的芙莉莲');
        expect(pushedExtra, same(preferredEp));
        expect(lastPlayedStorage.get(1), 102);
      },
    );

    testWidgets(
      '1-tap quick resume falls back to /subject/:id with SnackBar when no source matches',
      (tester) async {
        final api = MockSubjectApi();
        when(() => api.getSubject(1)).thenAnswer(
          (_) async => _detail(1, '葬送的芙莉莲', [_ep(101, 1, '2026-10-01')]),
        );

        String? visitedDetailId;
        final router = GoRouter(
          initialLocation: '/collections',
          routes: [
            GoRoute(
              path: '/collections',
              builder: (_, _) => const MyCollectionScreen(),
            ),
            GoRoute(
              path: '/subject/:subjectId',
              builder: (_, state) {
                visitedDetailId = state.pathParameters['subjectId'];
                return const Scaffold(body: Text('DETAIL_SCREEN'));
              },
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2(
                (type) => _FakeMyCollectionsController(
                  const MyCollectionsPage(
                    items: [
                      MyCollectionSubject(
                        subjectId: 1,
                        name: 'Frieren',
                        nameCn: '葬送的芙莉莲',
                      ),
                    ],
                    hasMore: false,
                  ),
                ),
              ),
              subjectApiProvider.overrideWithValue(api),
              watchingProgressNowProvider.overrideWithValue(
                () => DateTime(2026, 12, 22),
              ),
              subjectEpisodeProgressControllerProvider(
                1,
              ).overrideWith(() => _FakeEpisodeProgressController(const {})),
              subjectEpisodesControllerProvider.overrideWith2(
                (arg) => _FakeSubjectEpisodesController(() async => const []),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('开始观看 EP.01'), findsOneWidget);
        await tester.tap(find.byKey(const Key('quick-resume-1')));
        await tester.pumpAndSettle();

        expect(find.text('DETAIL_SCREEN'), findsOneWidget);
        expect(visitedDetailId, '1');
        expect(find.text('未匹配到可直接播放的片源，已打开番剧详情'), findsOneWidget);
      },
    );

    testWidgets(
      'pull-to-refresh on doing tab invalidates watching progress cache and reloads counts',
      (tester) async {
        final api = MockSubjectApi();
        var subjectCalls = 0;
        when(() => api.getSubject(1)).thenAnswer((_) async {
          subjectCalls++;
          return _detail(1, '葬送的芙莉莲', [
            _ep(101, 1, '2026-10-01'),
            if (subjectCalls >= 2) _ep(102, 2, '2026-10-08'),
          ]);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2(
                (type) => _FakeMyCollectionsController(
                  const MyCollectionsPage(
                    items: [
                      MyCollectionSubject(
                        subjectId: 1,
                        name: 'Frieren',
                        nameCn: '葬送的芙莉莲',
                      ),
                    ],
                    hasMore: false,
                  ),
                ),
              ),
              subjectApiProvider.overrideWithValue(api),
              watchingProgressNowProvider.overrideWithValue(
                () => DateTime(2026, 12, 22),
              ),
              subjectEpisodeProgressControllerProvider(1).overrideWith(
                () => _FakeEpisodeProgressController({
                  101: EpisodeWatchStatus.watched,
                }),
              ),
            ],
            child: const MaterialApp(home: MyCollectionScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('已看 1 / 1 话'), findsOneWidget);
        expect(subjectCalls, 1);

        // Trigger RefreshIndicator pull-to-refresh
        await tester.fling(
          find.byType(WatchingCollectionListCard),
          const Offset(0, 300),
          1000,
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(subjectCalls, 2);
        expect(find.text('已看 1 / 2 话'), findsOneWidget);
        expect(find.byKey(const Key('unwatched-badge-1')), findsOneWidget);
      },
    );
  });
}
