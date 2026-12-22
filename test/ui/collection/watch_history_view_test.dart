import 'package:animeko_flutter/app/router.dart';
import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/ui/collection/watch_history_view.dart';
import 'package:animeko_flutter/ui/common/cached_anime_image.dart';
import 'package:animeko_flutter/ui/common/empty_view.dart';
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

class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated('user-1');
}

class _TestMediaEpisode extends MediaEpisode {
  _TestMediaEpisode({required this.sourceId, required this.title});

  @override
  final String sourceId;

  @override
  final String title;
}

class _FakeSubjectEpisodesController extends SubjectEpisodesController {
  _FakeSubjectEpisodesController(this._episodes);

  final List<MergedEpisode> _episodes;

  @override
  Future<List<MergedEpisode>> build({
    required int subjectId,
    required String subjectName,
  }) async => _episodes;
}

Future<WatchHistoryStorage> _seedStorage(
  List<WatchHistoryEntry> entries,
) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final storage = WatchHistoryStorage(prefs);
  for (final entry in entries.reversed) {
    await storage.upsert(entry);
  }
  return storage;
}

void main() {
  group('WatchHistoryView', () {
    testWidgets('shows EmptyView when history is empty', (tester) async {
      final storage = await _seedStorage(const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchHistoryStorageProvider.overrideWith((ref) async => storage),
          ],
          child: const MaterialApp(home: Scaffold(body: WatchHistoryView())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(EmptyView), findsOneWidget);
      expect(find.textContaining('观看记录'), findsOneWidget);
    });

    testWidgets(
      'renders subject name, episode progress percentage, and relative time',
      (tester) async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final storage = await _seedStorage([
          WatchHistoryEntry(
            subjectId: 101,
            subjectName: '葬送的芙莉莲',
            imageUrl: 'https://bgm.tv/frieren.jpg',
            episodeTitle: '第03话',
            sourceId: 'mikan',
            bangumiEpisodeId: 1003,
            positionMs: 720000, // 12 min
            durationMs: 1440000, // 24 min -> 50%
            updatedAtMillis: now - const Duration(minutes: 15).inMilliseconds,
          ),
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              watchHistoryStorageProvider.overrideWith((ref) async => storage),
            ],
            child: const MaterialApp(home: Scaffold(body: WatchHistoryView())),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('葬送的芙莉莲'), findsOneWidget);
        expect(find.textContaining('第03话'), findsOneWidget);
        expect(find.textContaining('50%'), findsOneWidget);
        expect(find.textContaining('15 分钟前'), findsOneWidget);
      },
    );

    testWidgets('supports deleting a single item and clearing all history', (
      tester,
    ) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final storage = await _seedStorage([
        WatchHistoryEntry(
          subjectId: 101,
          subjectName: '葬送的芙莉莲',
          episodeTitle: '第03话',
          sourceId: 'mikan',
          positionMs: 300000,
          durationMs: 1440000,
          updatedAtMillis: now,
        ),
        WatchHistoryEntry(
          subjectId: 202,
          subjectName: '迷宫饭',
          episodeTitle: '第01话',
          sourceId: 'mikan',
          positionMs: 600000,
          durationMs: 1440000,
          updatedAtMillis: now - 60000,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            watchHistoryStorageProvider.overrideWith((ref) async => storage),
          ],
          child: const MaterialApp(home: Scaffold(body: WatchHistoryView())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('葬送的芙莉莲'), findsOneWidget);
      expect(find.text('迷宫饭'), findsOneWidget);

      // Remove single entry (101)
      await tester.tap(find.byKey(const ValueKey('delete_history_101')));
      await tester.pumpAndSettle();

      expect(find.text('葬送的芙莉莲'), findsNothing);
      expect(find.text('迷宫饭'), findsOneWidget);
      expect((await storage.getAll()).map((e) => e.subjectId), [202]);

      // Clear remaining history via confirmation dialog
      await tester.tap(find.text('清空历史'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '清空'));
      await tester.pumpAndSettle();

      expect(find.byType(EmptyView), findsOneWidget);
      expect(await storage.getAll(), isEmpty);
    });

    testWidgets(
      'tapping item opens subject detail and tapping 继续播放 opens player when matched',
      (tester) async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final storage = await _seedStorage([
          WatchHistoryEntry(
            subjectId: 101,
            subjectName: '葬送的芙莉莲',
            episodeTitle: '第03话',
            sourceId: 'mikan',
            bangumiEpisodeId: 1003,
            positionMs: 300000,
            durationMs: 1440000,
            updatedAtMillis: now,
          ),
        ]);

        String? lastNavigatedRoute;
        Object? lastExtra;
        final router = GoRouter(
          initialLocation: '/history',
          routes: [
            GoRoute(
              path: '/history',
              builder: (_, _) => const Scaffold(body: WatchHistoryView()),
            ),
            GoRoute(
              path: '/subject/:id',
              builder: (context, state) {
                lastNavigatedRoute = state.uri.toString();
                return Scaffold(
                  appBar: AppBar(),
                  body: const Text('DETAIL_PAGE'),
                );
              },
              routes: [
                GoRoute(
                  path: 'play',
                  builder: (context, state) {
                    lastNavigatedRoute = state.uri.toString();
                    lastExtra = state.extra;
                    return Scaffold(
                      appBar: AppBar(),
                      body: const Text('PLAYER_PAGE'),
                    );
                  },
                ),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        final matchedEpisode = MergedEpisode(
          episode: _TestMediaEpisode(sourceId: 'mikan', title: '第03话'),
          sourceId: 'mikan',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(_FakeAuthController.new),
              watchHistoryStorageProvider.overrideWith((ref) async => storage),
              subjectEpisodesControllerProvider.overrideWith2(
                (arg) => _FakeSubjectEpisodesController([matchedEpisode]),
              ),
              appRouterProvider.overrideWithValue(router),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Tap row -> detail page
        await tester.tap(find.text('葬送的芙莉莲'));
        await tester.pumpAndSettle();
        expect(find.text('DETAIL_PAGE'), findsOneWidget);
        expect(lastNavigatedRoute, contains('/subject/101'));

        // Go back and tap 继续播放 -> player page
        router.pop();
        await tester.pumpAndSettle();

        await tester.tap(find.text('继续播放'));
        await tester.pumpAndSettle();
        expect(find.text('PLAYER_PAGE'), findsOneWidget);
        expect(lastNavigatedRoute, contains('/subject/101/play'));
        expect(lastExtra, matchedEpisode);
      },
    );

    testWidgets(
      'backfills missing cover imageUrl for existing entries without covers',
      (tester) async {
        final storage = await _seedStorage(const [
          WatchHistoryEntry(
            subjectId: 303,
            subjectName: '药屋少女的呢喃 第三季',
            imageUrl: null,
            episodeTitle: '蝗虫',
            sourceId: 'xifan',
            positionMs: 60000,
            durationMs: 1440000,
            updatedAtMillis: 1700000000000,
          ),
        ]);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              watchHistoryStorageProvider.overrideWith((ref) async => storage),
              bangumiEpisodeCollectionApiProvider.overrideWithValue(
                _FakeBangumiCoverApi(const {
                  303: 'https://lain.bgm.tv/pic/cover/c/303.jpg',
                }),
              ),
            ],
            child: const MaterialApp(home: Scaffold(body: WatchHistoryView())),
          ),
        );
        await tester.pumpAndSettle();

        final image = tester.widget<CachedAnimeImage>(
          find.byType(CachedAnimeImage),
        );
        expect(image.imageUrl, 'https://lain.bgm.tv/pic/cover/c/303.jpg');
        expect(
          (await storage.getAll()).single.imageUrl,
          'https://lain.bgm.tv/pic/cover/c/303.jpg',
        );
      },
    );
  });
}
