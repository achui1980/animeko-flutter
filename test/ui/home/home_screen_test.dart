import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/download/download_queue_controller.dart';
import 'package:animeko_flutter/ui/download/download_badge_button.dart';
import 'package:animeko_flutter/domain/home/home_recommendations_controller.dart';
import 'package:animeko_flutter/domain/home/trending_controller.dart';
import 'package:animeko_flutter/domain/subject_card.dart';
import 'package:animeko_flutter/ui/common/anime_cover_card.dart';
import 'package:animeko_flutter/ui/home/home_screen.dart';
import 'package:animeko_flutter/ui/home/trending_carousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated('user-1');
}

class _FakeUnauthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthUnauthenticated();
}

class _NoopBangumiEpisodeCollectionApi extends BangumiEpisodeCollectionApi {
  @override
  Future<String?> getSubjectCoverUrl(int subjectId) async => null;
}

class _FakeQueue extends DownloadQueueController {
  @override
  Future<Map<String, DownloadQueueItem>> build() async => {
    'queued': const DownloadQueueItem(status: DownloadQueueStatus.queued),
    'downloading': const DownloadQueueItem(
      status: DownloadQueueStatus.downloading,
    ),
    'completed': const DownloadQueueItem(status: DownloadQueueStatus.completed),
    'failed': const DownloadQueueItem(status: DownloadQueueStatus.failed),
  };
}

class _FakeHomeRecommendationsController extends HomeRecommendationsController {
  @override
  Future<HomeRecommendationsPage> build() async {
    return const HomeRecommendationsPage(
      items: [
        SubjectCard(
          id: 2,
          name: 'Bar',
          nameCn: 'Bar',
          imageUrl: 'https://example.com/2.png',
        ),
      ],
      hasMore: false,
    );
  }
}

/// Records [loadMore] calls instead of hitting the (unavailable in tests)
/// API, so tests can assert whether pagination was spuriously triggered.
/// `hasMore: true` so a real bug -- e.g. the load-more scroll listener
/// reacting to bubbled notifications from a nested scrollable such as
/// `TrendingCarousel` -- would actually call [loadMore] if not fixed.
class _RecordingHomeRecommendationsController
    extends HomeRecommendationsController {
  int loadMoreCallCount = 0;

  @override
  Future<HomeRecommendationsPage> build() async {
    return const HomeRecommendationsPage(
      items: [
        SubjectCard(
          id: 2,
          name: 'Bar',
          nameCn: 'Bar',
          imageUrl: 'https://example.com/2.png',
        ),
      ],
      hasMore: true,
    );
  }

  @override
  Future<void> loadMore() async {
    loadMoreCallCount++;
  }
}

class _FailingHomeRecommendationsController
    extends HomeRecommendationsController {
  @override
  Future<HomeRecommendationsPage> build() async {
    throw Exception('rec offline');
  }
}

Widget _wrap(Widget child) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(() => _FakeAuthenticatedController()),
      trendingProvider.overrideWith(
        (ref) async => const [
          SubjectCard(
            id: 1,
            name: 'Foo',
            nameCn: 'Foo',
            imageUrl: 'https://example.com/1.png',
          ),
        ],
      ),
      homeRecommendationsControllerProvider.overrideWith(
        () => _FakeHomeRecommendationsController(),
      ),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  testWidgets('refresh reloads watch history', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = WatchHistoryStorage(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeUnauthenticatedController(),
          ),
          trendingProvider.overrideWith((ref) async => const []),
          watchHistoryStorageProvider.overrideWith((ref) async => storage),
          bangumiEpisodeCollectionApiProvider.overrideWithValue(
            _NoopBangumiEpisodeCollectionApi(),
          ),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('继续观看'), findsNothing);
    await storage.upsert(
      const WatchHistoryEntry(
        subjectId: 7,
        subjectName: 'New history',
        episodeTitle: 'Episode',
        sourceId: 'source',
        positionMs: 1,
        durationMs: 2,
        updatedAtMillis: 1,
      ),
    );
    await tester.tap(find.byTooltip('刷新'));
    await tester.pump();
    await tester.pump();
    expect(find.text('New history'), findsOneWidget);
  });
  testWidgets('shows continue watching and removes its history entry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = WatchHistoryStorage(await SharedPreferences.getInstance());
    await storage.upsert(
      const WatchHistoryEntry(
        subjectId: 7,
        subjectName: 'Test show',
        episodeTitle: 'Episode 3',
        sourceId: 'source',
        positionMs: 50,
        durationMs: 100,
        updatedAtMillis: 1,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeUnauthenticatedController(),
          ),
          trendingProvider.overrideWith((ref) async => const []),
          watchHistoryStorageProvider.overrideWith((ref) async => storage),
          bangumiEpisodeCollectionApiProvider.overrideWithValue(
            _NoopBangumiEpisodeCollectionApi(),
          ),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('Test show'), findsOneWidget);
    expect(find.textContaining('Episode 3'), findsOneWidget);
    expect(find.textContaining('50%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('remove_continue_7')));
    await tester.pump();
    await tester.pump();
    expect(await storage.getAll(), isEmpty);
    expect(find.text('继续观看'), findsNothing);
  });
  testWidgets('download badge counts only queued and downloading items', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeUnauthenticatedController(),
          ),
          trendingProvider.overrideWith((ref) async => const []),
          downloadQueueControllerProvider.overrideWith(() => _FakeQueue()),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
    final badge = tester.widget<DownloadBadgeButton>(
      find.byType(DownloadBadgeButton),
    );
    expect(badge.activeCount, 2);
    expect(badge.downloadState, DownloadButtonState.downloading);
  });
  // Bounded pumps, not pumpAndSettle(): TrendingCarousel owns a
  // Timer.periodic that keeps scheduling frames every simulated 5
  // seconds for as long as the widget stays mounted, so pumpAndSettle()
  // would never see "no more frames scheduled".
  testWidgets(
    'shows the trending carousel and recommendations grid with Chinese titles',
    (tester) async {
      await tester.pumpWidget(_wrap(const HomeScreen()));
      await tester.pump();
      await tester.pump();

      expect(find.text('最近热门'), findsOneWidget);
      expect(find.text('为你推荐'), findsOneWidget);
      expect(find.byType(TrendingCarousel), findsOneWidget);
      expect(find.text('Foo'), findsOneWidget);
      expect(find.byType(AnimeCoverCard), findsOneWidget);
      expect(find.text('Bar'), findsOneWidget);
    },
  );

  testWidgets('AppBar shows the collection action', (tester) async {
    await tester.pumpWidget(_wrap(const HomeScreen()));
    await tester.pump();
    await tester.pump();

    expect(find.byIcon(Icons.history), findsOneWidget);
  });

  testWidgets(
    "the trending carousel's own auto-advance/scrolling does not trigger "
    'loadMore on the recommendations controller',
    (tester) async {
      final recController = _RecordingHomeRecommendationsController();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthenticatedController(),
            ),
            trendingProvider.overrideWith(
              (ref) async => const [
                SubjectCard(
                  id: 1,
                  name: 'Foo',
                  nameCn: 'Foo',
                  imageUrl: 'https://example.com/1.png',
                ),
                SubjectCard(
                  id: 3,
                  name: 'Baz',
                  nameCn: 'Baz',
                  imageUrl: 'https://example.com/3.png',
                ),
              ],
            ),
            homeRecommendationsControllerProvider.overrideWith(
              () => recController,
            ),
          ],
          child: MaterialApp(home: const HomeScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Let the carousel's internal 5-second auto-advance Timer.periodic
      // fire and its animateToItem animation actually run (bounded pumps,
      // never pumpAndSettle() -- the periodic timer means it would never
      // observe "no more scheduled frames").
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));

      expect(
        recController.loadMoreCallCount,
        0,
        reason:
            'The carousel auto-advancing its own nested horizontal '
            'Scrollable must not be mistaken for the user scrolling the '
            "outer CustomScrollView near the grid's bottom.",
      );
    },
  );

  testWidgets('guest (unauthenticated) sees a login prompt instead of the '
      'recommendations grid', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeUnauthenticatedController(),
          ),
          trendingProvider.overrideWith(
            (ref) async => const [
              SubjectCard(
                id: 1,
                name: 'Foo',
                nameCn: 'Foo',
                imageUrl: 'https://example.com/1.png',
              ),
            ],
          ),
          homeRecommendationsControllerProvider.overrideWith(
            () => _FakeHomeRecommendationsController(),
          ),
        ],
        child: MaterialApp(home: const HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    // The public "最近热门" trending carousel is unaffected...
    expect(find.text('最近热门'), findsOneWidget);
    expect(find.byType(TrendingCarousel), findsOneWidget);
    // ...the auth-jwt-gated "为你推荐" section heading still shows
    // (matching the original Animeko app's behavior)...
    expect(find.text('为你推荐'), findsOneWidget);
    // ...but a login prompt replaces the grid instead of a doomed-to-401
    // fetch, and no recommendation cards are shown.
    expect(find.text('登录后即可查看推荐内容'), findsOneWidget);
    expect(find.byType(AnimeCoverCard), findsNothing);
  });

  testWidgets('AniMeow header uses native TextStyle without GoogleFonts', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const HomeScreen()));
    await tester.pump();

    final titleText = tester.widget<Text>(find.text('AniMeow'));
    expect(titleText.style?.fontFamily ?? '', isNot(contains('Fredoka')));
    expect(titleText.style?.letterSpacing, -0.5);
  });

  testWidgets(
    'displays localized Chinese error messages on trending and recommendation failures',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthenticatedController(),
            ),
            trendingProvider.overrideWith(
              (ref) => Future<List<SubjectCard>>.error(Exception('trend down')),
            ),
            homeRecommendationsControllerProvider.overrideWith(
              () => _FailingHomeRecommendationsController(),
            ),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('加载热门番剧失败：'), findsOneWidget);
      expect(find.textContaining('加载推荐失败：'), findsOneWidget);
    },
  );

  testWidgets('AppBar rankings button pushes /rankings', (tester) async {
    String? pushedLocation;
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
        GoRoute(
          path: '/rankings',
          builder: (_, state) {
            pushedLocation = state.uri.toString();
            return const Scaffold(body: Text('RankingsStub'));
          },
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authControllerProvider.overrideWith(
            () => _FakeAuthenticatedController(),
          ),
          trendingProvider.overrideWith((ref) async => const <SubjectCard>[]),
          homeRecommendationsControllerProvider.overrideWith(
            () => _FakeHomeRecommendationsController(),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump();

    final rankingsBtn = find.byKey(const Key('home-rankings-button'));
    expect(rankingsBtn, findsOneWidget);
    expect(find.byTooltip('排行榜'), findsOneWidget);

    await tester.tap(rankingsBtn);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(pushedLocation, '/rankings');
    expect(find.text('RankingsStub'), findsOneWidget);
  });
}
