import 'dart:async';

import 'package:animeko_flutter/data/play/last_played_episode_storage.dart';
import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/data/subject/collection_type.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/subject/subject_episode_progress_controller.dart';
import 'package:animeko_flutter/domain/subject/watching_collection_progress_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockSubjectApi extends Mock implements SubjectApi {}

class _FakeEpisodeProgressController extends SubjectEpisodeProgressController {
  _FakeEpisodeProgressController(this._statusesBySubject);

  final Map<int, Map<int, EpisodeWatchStatus>> _statusesBySubject;

  @override
  Future<Map<int, EpisodeWatchStatus>> build(int subjectId) async {
    return _statusesBySubject[subjectId] ?? const {};
  }
}

SubjectEpisode _ep(
  int id,
  num sort, {
  String? ep,
  String type = 'MAIN',
  String airdate = '2026-01-01',
  String name = '',
  String nameCn = '',
}) {
  return SubjectEpisode(
    episodeId: id,
    sort: sort,
    ep: ep ?? (sort == sort.roundToDouble() ? '${sort.toInt()}' : '$sort'),
    type: type,
    name: name.isEmpty ? 'Episode $sort' : name,
    nameCn: nameCn,
    airdate: airdate,
  );
}

SubjectDetail _detail(int id, List<SubjectEpisode>? episodes) {
  return SubjectDetail(
    id: id,
    name: 'Subject $id',
    nameCn: '番剧 $id',
    summary: '',
    airDate: '2026-01-01',
    tags: const [],
    selfRating: const SelfRating(score: 0, tags: [], isPrivate: false),
    episodes: episodes,
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('MyCollectionSubject.episodes', () {
    test(
      'parses optional episodes list when present and keeps null when absent',
      () {
        final withoutEpisodes = MyCollectionSubject.fromJson({
          'id': 10,
          'name': 'Frieren',
          'nameCn': '葬送的芙莉莲',
          'collectionType': 'DOING',
        });
        expect(withoutEpisodes.subjectId, 10);
        expect(withoutEpisodes.collectionType, CollectionType.doing);
        expect(withoutEpisodes.episodes, isNull);

        final withEpisodes = MyCollectionSubject.fromJson({
          'subjectId': 11,
          'name': 'Dungeon Meshi',
          'nameCn': '迷宫饭',
          'collectionType': 'DOING',
          'episodes': [
            {
              'episodeId': 101,
              'sort': 1,
              'ep': '1',
              'type': 'MAIN',
              'name': 'Ep 1',
              'nameCn': '第一话',
              'airdate': '2024-01-04',
            },
          ],
        });
        expect(withEpisodes.episodes, isNotNull);
        expect(withEpisodes.episodes!.length, 1);
        expect(withEpisodes.episodes!.first.episodeId, 101);
        expect(withEpisodes.episodes!.first.nameCn, '第一话');
      },
    );
  });

  group('WatchingSubjectProgress formatting', () {
    test('formats progressText and nextEpisodeLabel across states', () {
      final ep1 = _ep(1, 1, ep: '1', nameCn: '启程');
      final ep6 = _ep(6, 6, ep: '6', nameCn: '激战');

      final startProgress = WatchingSubjectProgress(
        subjectId: 1,
        watchedCount: 0,
        airedCount: 8,
        totalCount: 12,
        unwatchedAiredCount: 8,
        nextEpisode: ep1,
      );
      expect(startProgress.progressText, '已看 0 / 12 话');
      expect(startProgress.nextEpisodeLabel, '开始观看 EP.01');

      final midProgress = WatchingSubjectProgress(
        subjectId: 1,
        watchedCount: 5,
        airedCount: 8,
        totalCount: 12,
        unwatchedAiredCount: 3,
        nextEpisode: ep6,
      );
      expect(midProgress.progressText, '已看 5 / 12 话');
      expect(midProgress.nextEpisodeLabel, '续播 EP.06');

      const unknownTotalWithAired = WatchingSubjectProgress(
        subjectId: 2,
        watchedCount: 3,
        airedCount: 6,
        totalCount: 0,
        unwatchedAiredCount: 3,
        nextEpisode: null,
      );
      expect(unknownTotalWithAired.progressText, '已看 3 / 更新至 6 话');
      expect(unknownTotalWithAired.nextEpisodeLabel, isNull);

      const unknownAll = WatchingSubjectProgress(
        subjectId: 3,
        watchedCount: 2,
        airedCount: 0,
        totalCount: 0,
        unwatchedAiredCount: 0,
        nextEpisode: null,
      );
      expect(unknownAll.progressText, '已看 2 话');
    });
  });

  group('watchingSubjectProgressProvider', () {
    test(
      'computes watchedCount, airedCount, unwatchedAiredCount, and picks first unwatched aired MAIN episode',
      () async {
        final api = _MockSubjectApi();
        final fixedNow = DateTime(2026, 6, 15);
        when(() => api.getSubject(100)).thenAnswer(
          (_) async => _detail(100, [
            _ep(1001, 1, airdate: '2026-05-01'),
            _ep(1002, 2, airdate: '2026-05-08'),
            _ep(1003, 3, airdate: '2026-05-15'),
            _ep(1004, 4, airdate: '2026-06-15'), // today -> aired
            _ep(1005, 5, airdate: '2026-06-22'), // future -> unaired
            _ep(1006, 6, airdate: ''), // empty while others known -> unaired
            _ep(9001, 1, type: 'SP', airdate: '2026-05-01'), // non-MAIN ignored
          ]),
        );

        final container = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            watchingProgressNowProvider.overrideWithValue(() => fixedNow),
            subjectEpisodeProgressControllerProvider.overrideWith2(
              (subjectId) => _FakeEpisodeProgressController({
                100: {
                  1001: EpisodeWatchStatus.watched,
                  1002: EpisodeWatchStatus.watched,
                  9001: EpisodeWatchStatus.watched,
                },
              }),
            ),
          ],
        );
        addTearDown(container.dispose);

        final progress = await container.read(
          watchingSubjectProgressProvider(100).future,
        );
        expect(progress, isNotNull);
        expect(progress!.totalCount, 6);
        expect(progress.airedCount, 4);
        expect(progress.watchedCount, 2);
        expect(progress.unwatchedAiredCount, 2);
        expect(progress.nextEpisode?.episodeId, 1003);
        expect(progress.nextEpisodeLabel, '续播 EP.03');
      },
    );

    test(
      'treats all MAIN episodes as aired when every airdate is empty',
      () async {
        final api = _MockSubjectApi();
        when(() => api.getSubject(200)).thenAnswer(
          (_) async => _detail(200, [
            _ep(2001, 1, airdate: ''),
            _ep(2002, 2, airdate: ''),
            _ep(2003, 3, airdate: ''),
          ]),
        );

        final container = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            subjectEpisodeProgressControllerProvider.overrideWith2(
              (subjectId) => _FakeEpisodeProgressController({
                200: {2001: EpisodeWatchStatus.watched},
              }),
            ),
          ],
        );
        addTearDown(container.dispose);

        final progress = await container.read(
          watchingSubjectProgressProvider(200).future,
        );
        expect(progress, isNotNull);
        expect(progress!.airedCount, 3);
        expect(progress.watchedCount, 1);
        expect(progress.unwatchedAiredCount, 2);
        expect(progress.nextEpisode?.episodeId, 2002);
      },
    );

    test(
      'falls back to LastPlayedEpisodeStorage when all aired episodes are watched, else null',
      () async {
        final api = _MockSubjectApi();
        final fixedNow = DateTime(2026, 6, 15);
        when(() => api.getSubject(300)).thenAnswer(
          (_) async => _detail(300, [
            _ep(3001, 1, airdate: '2026-06-01'),
            _ep(3002, 2, airdate: '2026-06-08'),
            _ep(3003, 3, airdate: '2026-06-29'), // unaired
          ]),
        );

        final prefs = await SharedPreferences.getInstance();
        final lastStorage = LastPlayedEpisodeStorage(prefs);

        // First without LastPlayedEpisodeStorage -> nextEpisode is null when caught up
        final container1 = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            watchingProgressNowProvider.overrideWithValue(() => fixedNow),
            lastPlayedEpisodeStorageProvider.overrideWith(
              (ref) async => lastStorage,
            ),
            subjectEpisodeProgressControllerProvider.overrideWith2(
              (subjectId) => _FakeEpisodeProgressController({
                300: {
                  3001: EpisodeWatchStatus.watched,
                  3002: EpisodeWatchStatus.watched,
                },
              }),
            ),
          ],
        );
        addTearDown(container1.dispose);

        final caughtUp = await container1.read(
          watchingSubjectProgressProvider(300).future,
        );
        expect(caughtUp!.unwatchedAiredCount, 0);
        expect(caughtUp.nextEpisode, isNull);

        // With LastPlayedEpisodeStorage pointing to playable episode -> falls back to it
        await lastStorage.set(300, 3003);
        final container2 = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            watchingProgressNowProvider.overrideWithValue(() => fixedNow),
            lastPlayedEpisodeStorageProvider.overrideWith(
              (ref) async => lastStorage,
            ),
            subjectEpisodeProgressControllerProvider.overrideWith2(
              (subjectId) => _FakeEpisodeProgressController({
                300: {
                  3001: EpisodeWatchStatus.watched,
                  3002: EpisodeWatchStatus.watched,
                },
              }),
            ),
          ],
        );
        addTearDown(container2.dispose);

        final withStored = await container2.read(
          watchingSubjectProgressProvider(300).future,
        );
        expect(withStored!.nextEpisode?.episodeId, 3003);
      },
    );

    test(
      'falls back to local WatchHistoryStorage when Bangumi statuses are empty',
      () async {
        final api = _MockSubjectApi();
        when(() => api.getSubject(400)).thenAnswer(
          (_) async => _detail(400, [
            _ep(4001, 1, airdate: '2026-01-01'),
            _ep(4002, 2, airdate: '2026-01-08'),
            _ep(4003, 3, airdate: '2026-01-15'),
          ]),
        );

        final prefs = await SharedPreferences.getInstance();
        final watchStorage = WatchHistoryStorage(prefs);
        await watchStorage.upsert(
          const WatchHistoryEntry(
            subjectId: 400,
            subjectName: '番剧 400',
            episodeTitle: '第02话',
            sourceId: 'mikan',
            bangumiEpisodeId: 4002,
            positionMs: 1380000,
            durationMs: 1400000,
            updatedAtMillis: 1000,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            watchHistoryStorageProvider.overrideWith(
              (ref) async => watchStorage,
            ),
            subjectEpisodeProgressControllerProvider.overrideWith2(
              (subjectId) => _FakeEpisodeProgressController(const {}),
            ),
          ],
        );
        addTearDown(container.dispose);

        final progress = await container.read(
          watchingSubjectProgressProvider(400).future,
        );
        expect(progress, isNotNull);
        expect(progress!.watchedCount, 2);
        expect(progress.unwatchedAiredCount, 1);
        expect(progress.nextEpisode?.episodeId, 4003);
      },
    );

    test(
      'bounds concurrent fetches to at most 4 and caches results until invalidated',
      () async {
        final api = _MockSubjectApi();
        var activeFetches = 0;
        var maxObservedConcurrency = 0;
        final gates = <int, Completer<void>>{
          for (var id = 1; id <= 10; id++) id: Completer<void>(),
        };

        when(() => api.getSubject(any())).thenAnswer((invocation) async {
          final id = invocation.positionalArguments.first as int;
          activeFetches++;
          if (activeFetches > maxObservedConcurrency) {
            maxObservedConcurrency = activeFetches;
          }
          try {
            await gates[id]?.future;
            return _detail(id, [_ep(id * 10 + 1, 1, airdate: '2026-01-01')]);
          } finally {
            activeFetches--;
          }
        });

        final container = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            subjectEpisodeProgressControllerProvider.overrideWith2(
              (subjectId) => _FakeEpisodeProgressController(const {}),
            ),
          ],
        );
        addTearDown(container.dispose);

        final futures = [
          for (var id = 1; id <= 10; id++)
            container.read(watchingSubjectProgressProvider(id).future),
        ];

        // Allow microtasks to schedule initial batch
        await Future<void>.delayed(Duration.zero);
        expect(activeFetches, 4);
        expect(maxObservedConcurrency, 4);

        // Complete all gates one by one
        for (var id = 1; id <= 10; id++) {
          gates[id]!.complete();
          await Future<void>.delayed(Duration.zero);
        }

        final results = await Future.wait(futures);
        expect(results.length, 10);
        expect(maxObservedConcurrency, lessThanOrEqualTo(4));
        verify(() => api.getSubject(1)).called(1);

        // Invalidating provider WITHOUT clearing cache serves cached result without network call
        container.invalidate(watchingSubjectProgressProvider(1));
        final cached = await container.read(
          watchingSubjectProgressProvider(1).future,
        );
        expect(cached?.subjectId, 1);
        verifyNever(() => api.getSubject(1));

        // Calling invalidateWatchingProgressCache(1) + invalidating provider triggers fresh fetch
        gates[1] = Completer<void>()..complete();
        invalidateWatchingProgressCache(1);
        container.invalidate(watchingSubjectProgressProvider(1));
        final refreshed = await container.read(
          watchingSubjectProgressProvider(1).future,
        );
        expect(refreshed?.subjectId, 1);
        verify(() => api.getSubject(1)).called(1);
      },
    );

    test(
      'evicts cached progress when SubjectEpisodeProgressController mutates while watchingSubjectProgress is unmounted',
      () async {
        final api = _MockSubjectApi();
        when(() => api.getSubject(500)).thenAnswer(
          (_) async => _detail(500, [
            _ep(5001, 1, airdate: '2026-01-01'),
            _ep(5002, 2, airdate: '2026-01-08'),
          ]),
        );

        final container = ProviderContainer(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            watchingProgressNowProvider.overrideWithValue(
              () => DateTime(2026, 2, 1),
            ),
          ],
        );
        addTearDown(container.dispose);

        final before = await container.read(
          watchingSubjectProgressProvider(500).future,
        );
        expect(before?.watchedCount, 0);

        // Let autoDispose tear down watchingSubjectProgressProvider(500).
        await Future<void>.delayed(Duration.zero);

        await container
            .read(subjectEpisodeProgressControllerProvider(500).notifier)
            .markWatchedAuto(5001);

        // Allow microtasks after mutation; now re-read watchingSubjectProgressProvider(500).
        await Future<void>.delayed(Duration.zero);
        final after = await container.read(
          watchingSubjectProgressProvider(500).future,
        );
        expect(after?.watchedCount, 1);
        expect(after?.nextEpisode?.episodeId, 5002);
      },
    );
  });
}
