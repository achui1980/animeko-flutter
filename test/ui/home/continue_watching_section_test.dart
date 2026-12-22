import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/ui/common/cached_anime_image.dart';
import 'package:animeko_flutter/ui/home/continue_watching_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBangumiCoverApi extends BangumiEpisodeCollectionApi {
  _FakeBangumiCoverApi(this._covers);
  final Map<int, String> _covers;

  @override
  Future<String?> getSubjectCoverUrl(int subjectId) async => _covers[subjectId];

  @override
  void close() {}
}

class _Episode extends MediaEpisode {
  _Episode(this.sourceId, this.title);
  @override
  final String sourceId;
  @override
  final String title;
}

class _Episodes extends SubjectEpisodesController {
  _Episodes(this.episodes);
  final List<MergedEpisode> episodes;
  @override
  Future<List<MergedEpisode>> build({
    required int subjectId,
    required String subjectName,
  }) async => episodes;
}

const _entry = WatchHistoryEntry(
  subjectId: 7,
  subjectName: 'Anime & title',
  episodeTitle: 'Episode 3',
  sourceId: 'preferred',
  positionMs: 50,
  durationMs: 100,
  updatedAtMillis: 1,
);

void main() {
  testWidgets(
    'history button opens history and a retained home reloads on return',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = WatchHistoryStorage(
        await SharedPreferences.getInstance(),
      );
      await storage.upsert(_entry);
      String? tab;
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          StatefulShellRoute.indexedStack(
            builder: (_, _, shell) => shell,
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/home',
                    builder: (_, _) =>
                        const Scaffold(body: ContinueWatchingSection()),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/collection',
                    builder: (_, state) {
                      tab = state.uri.queryParameters['tab'];
                      return const Scaffold(body: Text('History'));
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchHistoryStorageProvider.overrideWith((ref) async => storage),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('观看历史'));
      await tester.pumpAndSettle();
      expect(tab, 'history');
      await storage.clear();
      router.go('/home');
      await tester.pumpAndSettle();
      expect(find.text('继续观看'), findsNothing);
    },
  );
  testWidgets('resumes the matching source and reloads after return', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = WatchHistoryStorage(await SharedPreferences.getInstance());
    await storage.upsert(_entry);
    final other = MergedEpisode(
      episode: _Episode('other', 'Episode 3'),
      sourceId: 'other',
    );
    final preferred = MergedEpisode(
      episode: _Episode('preferred', 'Episode 3'),
      sourceId: 'preferred',
    );
    Object? extra;
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: ContinueWatchingSection()),
        ),
        GoRoute(
          path: '/subject/:id/play',
          builder: (_, state) {
            extra = state.extra;
            return const Scaffold(body: Text('Player'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          watchHistoryStorageProvider.overrideWith((ref) async => storage),
          subjectEpisodesControllerProvider.overrideWith2(
            (arg) => _Episodes([other, preferred]),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anime & title'));
    await tester.pumpAndSettle();
    expect(find.text('Player'), findsOneWidget);
    expect(extra, same(preferred));
    await storage.clear();
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('继续观看'), findsNothing);
  });

  testWidgets('falls back to subject detail when no episode matches', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = WatchHistoryStorage(await SharedPreferences.getInstance());
    await storage.upsert(_entry);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: ContinueWatchingSection()),
        ),
        GoRoute(
          path: '/subject/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Detail ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          watchHistoryStorageProvider.overrideWith((ref) async => storage),
          subjectEpisodesControllerProvider.overrideWith2(
            (arg) => _Episodes([]),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Anime & title'));
    await tester.pumpAndSettle();
    expect(find.text('Detail 7'), findsOneWidget);
  });

  testWidgets(
    'backfills missing cover imageUrl from Bangumi API, renders CachedAnimeImage, and persists into WatchHistoryStorage',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = WatchHistoryStorage(
        await SharedPreferences.getInstance(),
      );
      await storage.upsert(_entry); // _entry has imageUrl == null

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchHistoryStorageProvider.overrideWith((ref) async => storage),
            bangumiEpisodeCollectionApiProvider.overrideWithValue(
              _FakeBangumiCoverApi(const {
                7: 'https://lain.bgm.tv/pic/cover/c/07.jpg',
              }),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ContinueWatchingSection()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final image = tester.widget<CachedAnimeImage>(
        find.byType(CachedAnimeImage),
      );
      expect(image.imageUrl, 'https://lain.bgm.tv/pic/cover/c/07.jpg');

      final healed = await storage.getAll();
      expect(healed.single.imageUrl, 'https://lain.bgm.tv/pic/cover/c/07.jpg');
    },
  );
}
