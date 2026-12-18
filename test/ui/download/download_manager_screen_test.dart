import 'package:animeko_flutter/data/download/downloaded_episode_repository.dart';
import 'package:animeko_flutter/data/download/downloaded_episodes_provider.dart';
import 'package:animeko_flutter/domain/download/download_queue_controller.dart';
import 'package:animeko_flutter/domain/download/local_file_playback_source.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/ui/download/download_manager_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeQueueController extends DownloadQueueController {
  @override
  Future<Map<String, DownloadQueueItem>> build() async => const {};
  @override
  void enqueue({
    required int subjectId,
    required String subjectName,
    required MergedEpisode episode,
  }) {}
}

void main() {
  late AppDatabase database;
  late DownloadedEpisodeRepository repository;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    database = AppDatabase(NativeDatabase.memory());
    repository = DownloadedEpisodeRepository(database);
  });

  tearDown(() => database.close());

  // downloadedEpisodesProvider is a real drift watchAll() stream; its
  // debounce Timer never fires under flutter_test's FakeAsync clock before
  // the tree is disposed, tripping the "Timer is still pending" invariant.
  // Snapshot the rows instead, matching the workaround already used in
  // download_panel_test.dart.
  Future<void> pumpScreen(WidgetTester tester) async {
    final rows = await repository.getAll();
    final summaries = rows
        .map(
          (row) => DownloadedEpisodeSummary(
            sourceId: row.sourceId,
            subjectId: row.subjectId,
            episodeKey: row.episodeKey,
            subjectName: row.subjectName,
            episodeLabel: row.episodeLabel,
            localPath: row.localPath,
            status: row.status,
            errorMessage: row.errorMessage,
          ),
        )
        .toList();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          downloadedEpisodeRepositoryProvider.overrideWithValue(repository),
          downloadedEpisodesProvider.overrideWith(
            (ref) => Stream.value(summaries),
          ),
          downloadQueueControllerProvider.overrideWith(
            _FakeQueueController.new,
          ),
        ],
        child: const MaterialApp(home: DownloadManagerScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the 下载管理 title and an empty state, with no '
      'episode-selection tab (subjectId is null)', (tester) async {
    await pumpScreen(tester);

    expect(find.text('下载管理'), findsOneWidget);
    expect(find.text('暂无下载'), findsOneWidget);
    expect(find.text('选集下载'), findsNothing);
  });

  testWidgets('concurrency selector saves the selected limit', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3').last);
    await tester.pumpAndSettle();
    expect(
      (await SharedPreferences.getInstance()).getInt('download.max_concurrent'),
      3,
    );
  });

  testWidgets('lists a completed download across every subject', (
    tester,
  ) async {
    await repository.upsert(
      const DownloadedEpisodeWrite(
        sourceId: 'anime1',
        subjectId: 1,
        episodeKey: '1::anime1::第1集',
        subjectName: '测试番剧',
        episodeLabel: '第1集',
        localPath: '/tmp/a.mp4',
        episodeDir: '/tmp',
        format: 'mp4',
        status: DownloadStatus.completed,
      ),
    );

    await pumpScreen(tester);

    expect(find.text('测试番剧'), findsOneWidget);
  });

  testWidgets(
    'tapping a completed download row in DownloadManagerScreen navigates '
    'to the player route with LocalDownloadedEpisode',
    (tester) async {
      await repository.upsert(
        const DownloadedEpisodeWrite(
          sourceId: 'anime1',
          subjectId: 7,
          episodeKey: '7::anime1::第3集',
          subjectName: '孤独摇滚',
          episodeLabel: '第3集',
          localPath: '/offline/bocchi_03.mp4',
          episodeDir: '/offline',
          format: 'mp4',
          status: DownloadStatus.completed,
        ),
      );
      final rows = await repository.getAll();
      final summaries = rows
          .map(
            (row) => DownloadedEpisodeSummary(
              sourceId: row.sourceId,
              subjectId: row.subjectId,
              episodeKey: row.episodeKey,
              subjectName: row.subjectName,
              episodeLabel: row.episodeLabel,
              localPath: row.localPath,
              status: row.status,
              errorMessage: row.errorMessage,
            ),
          )
          .toList();

      MergedEpisode? pushedEpisode;
      final router = GoRouter(
        initialLocation: '/downloads',
        routes: [
          GoRoute(
            path: '/downloads',
            builder: (context, state) => const DownloadManagerScreen(),
          ),
          GoRoute(
            path: '/subject/:subjectId/play',
            builder: (context, state) {
              pushedEpisode = state.extra as MergedEpisode?;
              return Scaffold(
                body: Text(
                  '播放:${state.pathParameters['subjectId']}:${state.uri.queryParameters['name']}',
                ),
              );
            },
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadedEpisodeRepositoryProvider.overrideWithValue(repository),
            downloadedEpisodesProvider.overrideWith(
              (ref) => Stream.value(summaries),
            ),
            downloadQueueControllerProvider.overrideWith(
              _FakeQueueController.new,
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('孤独摇滚'));
      await tester.pumpAndSettle();

      expect(find.text('播放:7:孤独摇滚'), findsOneWidget);
      expect(pushedEpisode, isNotNull);
      expect(pushedEpisode!.episode, isA<LocalDownloadedEpisode>());
      expect(
        (pushedEpisode!.episode as LocalDownloadedEpisode).localPath,
        '/offline/bocchi_03.mp4',
      );
    },
  );
}
