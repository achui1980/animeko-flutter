// test/domain/play/subject_episodes_controller_test.dart
import 'dart:async';

import 'package:animeko_flutter/data/anime1/anime1_models.dart';
import 'package:animeko_flutter/data/omofun/omofun_models.dart';
import 'package:animeko_flutter/data/play/source_override_storage.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:animeko_flutter/domain/media/media_registry.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/subject_episodes_controller.dart';
import 'package:animeko_flutter/domain/subject/subject_detail_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCandidate implements MediaCandidate {
  const _FakeCandidate(this.sourceId, this.title, {this.id});
  @override
  final String sourceId;
  @override
  final String title;
  final String? id;
}

class _FakeEpisode implements MediaEpisode {
  const _FakeEpisode(this.sourceId, this.title);
  @override
  final String sourceId;
  @override
  final String title;
}

class MockMediaSource extends Mock implements MediaSource {}

class MockSubjectApi extends Mock implements SubjectApi {}

void main() {
  setUpAll(() {
    registerFallbackValue(const _FakeCandidate('fallback', 'fallback'));
  });

  group('SubjectEpisodesController', () {
    late MockMediaSource sourceA;
    late MockMediaSource sourceB;
    late ProviderContainer container;

    setUp(() {
      sourceA = MockMediaSource();
      sourceB = MockMediaSource();
      when(() => sourceA.id).thenReturn('a');
      when(() => sourceB.id).thenReturn('b');
      container = ProviderContainer(
        overrides: [
          mediaSourcesProvider.overrideWithValue([sourceA, sourceB]),
        ],
        // See Task 7's precedent (Plan 1c) for why riverpod 3.x's default
        // retry must be disabled for tests that expect a thrown
        // exception to propagate immediately from a bare
        // `container.read(provider.future)`.
        retry: (retryCount, error) => null,
      );
      addTearDown(container.dispose);
    });

    Future<List<MergedEpisode>> read() => container.read(
      subjectEpisodesControllerProvider(
        subjectId: 1,
        subjectName: '目标番剧',
      ).future,
    );

    test('merges episodes from every source that finds a match', () async {
      when(
        () => sourceA.search('目标番剧', subjectId: 1),
      ).thenAnswer((_) async => [const _FakeCandidate('a', '目标番剧')]);
      when(
        () => sourceA.listEpisodes(any()),
      ).thenAnswer((_) async => [const _FakeEpisode('a', 'A的第1集')]);
      when(
        () => sourceB.search('目标番剧', subjectId: 1),
      ).thenAnswer((_) async => [const _FakeCandidate('b', '目标番剧')]);
      when(
        () => sourceB.listEpisodes(any()),
      ).thenAnswer((_) async => [const _FakeEpisode('b', 'B的第1集')]);

      final result = await read();

      expect(result.map((e) => e.sourceId), containsAll(['a', 'b']));
      expect(
        result.map((e) => e.episode.title),
        containsAll(['A的第1集', 'B的第1集']),
      );
    });

    test('passes the subjectId through to every source', () async {
      when(
        () => sourceA.search(any(), subjectId: any(named: 'subjectId')),
      ).thenAnswer((_) async => []);
      when(
        () => sourceB.search(any(), subjectId: any(named: 'subjectId')),
      ).thenAnswer((_) async => []);

      await expectLater(read(), throwsA(isA<MediaNotFoundException>()));

      verify(() => sourceA.search('目标番剧', subjectId: 1)).called(1);
      verify(() => sourceB.search('目标番剧', subjectId: 1)).called(1);
    });

    test(
      'silently ignores a source that finds no matching candidate',
      () async {
        when(
          () => sourceA.search('目标番剧', subjectId: 1),
        ).thenAnswer((_) async => []);
        when(
          () => sourceB.search('目标番剧', subjectId: 1),
        ).thenAnswer((_) async => [const _FakeCandidate('b', '目标番剧')]);
        when(
          () => sourceB.listEpisodes(any()),
        ).thenAnswer((_) async => [const _FakeEpisode('b', 'B的第1集')]);

        final result = await read();

        expect(result, hasLength(1));
        expect(result.single.sourceId, 'b');
        verifyNever(() => sourceA.listEpisodes(any()));
      },
    );

    test('silently ignores a source whose search throws', () async {
      when(
        () => sourceA.search('目标番剧', subjectId: 1),
      ).thenThrow(Exception('network down'));
      when(
        () => sourceB.search('目标番剧', subjectId: 1),
      ).thenAnswer((_) async => [const _FakeCandidate('b', '目标番剧')]);
      when(
        () => sourceB.listEpisodes(any()),
      ).thenAnswer((_) async => [const _FakeEpisode('b', 'B的第1集')]);

      final result = await read();

      expect(result, hasLength(1));
      expect(result.single.sourceId, 'b');
    });

    test(
      'throws MediaNotFoundException when every source finds nothing',
      () async {
        when(
          () => sourceA.search(any(), subjectId: any(named: 'subjectId')),
        ).thenAnswer((_) async => []);
        when(
          () => sourceB.search(any(), subjectId: any(named: 'subjectId')),
        ).thenThrow(Exception('also down'));

        await expectLater(read(), throwsA(isA<MediaNotFoundException>()));
      },
    );

    test('queries all sources concurrently, not sequentially', () async {
      final order = <String>[];
      when(
        () => sourceA.search(any(), subjectId: any(named: 'subjectId')),
      ).thenAnswer((_) async {
        order.add('a-start');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        order.add('a-end');
        return [];
      });
      when(
        () => sourceB.search(any(), subjectId: any(named: 'subjectId')),
      ).thenAnswer((_) async {
        order.add('b-start');
        return [];
      });

      await expectLater(read(), throwsA(isA<MediaNotFoundException>()));

      // If the sources were queried sequentially, 'b-start' could only
      // appear after 'a-end'. Concurrent querying starts both before
      // either finishes.
      expect(order.indexOf('b-start'), lessThan(order.indexOf('a-end')));
    });

    group('manual source binding', () {
      test(
        'searches with customQuery and selects exact candidateId over closer title',
        () async {
          SharedPreferences.setMockInitialValues({});
          addTearDown(() => SharedPreferences.setMockInitialValues({}));
          final prefs = await SharedPreferences.getInstance();
          final storage = SourceOverrideStorage(prefs);
          await storage.setBinding(
            1,
            const SourceManualBinding(
              sourceId: 'a',
              candidateId: 'cat-200',
              candidateTitle: '完全不同的站内译名',
              customQuery: '站内特供关键词',
            ),
          );

          final c1 = const _FakeCandidate('a', '目标番剧', id: 'cat-100');
          final c2 = const _FakeCandidate('a', '完全不同的站内译名', id: 'cat-200');

          container = ProviderContainer(
            overrides: [
              mediaSourcesProvider.overrideWithValue([sourceA]),
              sourceOverrideStorageProvider.overrideWith(
                (ref) async => storage,
              ),
            ],
            retry: (retryCount, error) => null,
          );
          addTearDown(container.dispose);

          when(
            () => sourceA.search('站内特供关键词', subjectId: 1),
          ).thenAnswer((_) async => [c1, c2]);
          when(
            () => sourceA.listEpisodes(c2),
          ).thenAnswer((_) async => [const _FakeEpisode('a', '手动绑定第1集')]);

          final result = await read();

          expect(result.single.title, '手动绑定第1集');
          verifyNever(() => sourceA.search('目标番剧', subjectId: 1));
          verifyNever(() => sourceA.listEpisodes(c1));
        },
      );

      test(
        'falls back to title matching when bound candidateId is no longer in search results',
        () async {
          SharedPreferences.setMockInitialValues({});
          addTearDown(() => SharedPreferences.setMockInitialValues({}));
          final prefs = await SharedPreferences.getInstance();
          final storage = SourceOverrideStorage(prefs);
          await storage.setBinding(
            1,
            const SourceManualBinding(
              sourceId: 'a',
              candidateId: 'stale-id-999',
              candidateTitle: '药屋少女的呢喃',
              customQuery: '药屋少女',
            ),
          );

          final rotated = const _FakeCandidate(
            'a',
            '药屋少女的呢喃',
            id: 'new-id-888',
          );

          container = ProviderContainer(
            overrides: [
              mediaSourcesProvider.overrideWithValue([sourceA]),
              sourceOverrideStorageProvider.overrideWith(
                (ref) async => storage,
              ),
            ],
            retry: (retryCount, error) => null,
          );
          addTearDown(container.dispose);

          when(
            () => sourceA.search('药屋少女', subjectId: 1),
          ).thenAnswer((_) async => [rotated]);
          when(
            () => sourceA.listEpisodes(rotated),
          ).thenAnswer((_) async => [const _FakeEpisode('a', '回退标题匹配第1集')]);

          final result = await read();

          expect(result.single.title, '回退标题匹配第1集');
        },
      );

      test(
        'extracts stable candidate IDs across concrete MediaCandidate types',
        () {
          expect(
            mediaCandidateId(const Anime1Category(id: 42, title: 'T')),
            '42',
          );
          expect(
            mediaCandidateId(
              const XifanBangumi(
                id: 99,
                title: 'T',
                backend: XifanBackend.supabase,
              ),
            ),
            'supabase:99',
          );
          expect(
            mediaCandidateId(const OmofunCandidate(vodId: 'v12', title: 'T')),
            'v12',
          );
        },
      );
    });

    group('alias and original-name fallback', () {
      SubjectDetail makeDetail({
        String name = '薬屋のひとりごと',
        String nameCn = '药师少女的独语',
        List<String> aliases = const [],
      }) {
        return SubjectDetail(
          id: 1,
          name: name,
          nameCn: nameCn,
          summary: '',
          airDate: '2023-10-21',
          tags: const [],
          aliases: aliases,
          selfRating: const SelfRating(score: 0, tags: [], isPrivate: false),
        );
      }

      test(
        'retries with original name and up to 3 distinct aliases when subjectName finds no match',
        () async {
          final api = MockSubjectApi();
          when(() => api.getSubject(1)).thenAnswer(
            (_) async => makeDetail(
              name: '薬屋のひとりごと',
              nameCn: '药师少女的独语',
              aliases: const [
                '药师少女的独语', // duplicate of subjectName -> skipped
                '  ', // blank -> skipped
                '药屋少女的呢喃',
                'The Apothecary Diaries',
                '薬屋',
                '第四个别名不应触发',
              ],
            ),
          );

          container = ProviderContainer(
            overrides: [
              mediaSourcesProvider.overrideWithValue([sourceA]),
              subjectApiProvider.overrideWithValue(api),
            ],
            retry: (retryCount, error) => null,
          );
          addTearDown(container.dispose);

          // Pre-load detail as SubjectDetailScreen does.
          final sub = container.listen(
            subjectDetailControllerProvider(subjectId: 1),
            (_, _) {},
          );
          addTearDown(sub.close);
          await container.read(
            subjectDetailControllerProvider(subjectId: 1).future,
          );

          when(
            () => sourceA.search('药师少女的独语', subjectId: 1),
          ).thenAnswer((_) async => []);
          when(
            () => sourceA.search('薬屋のひとりごと', subjectId: 1),
          ).thenAnswer((_) async => []);
          when(
            () => sourceA.search('药屋少女的呢喃', subjectId: 1),
          ).thenAnswer((_) async => [const _FakeCandidate('a', '药屋少女的呢喃')]);
          when(
            () => sourceA.listEpisodes(any()),
          ).thenAnswer((_) async => [const _FakeEpisode('a', '第01集')]);

          final result = await container.read(
            subjectEpisodesControllerProvider(
              subjectId: 1,
              subjectName: '药师少女的独语',
            ).future,
          );

          expect(result.single.title, '第01集');
          verifyNever(
            () => sourceA.search('The Apothecary Diaries', subjectId: 1),
          );
          verifyNever(() => sourceA.search('第四个别名不应触发', subjectId: 1));
        },
      );

      test(
        'caps fallback alias searches to at most 3 distinct non-empty aliases',
        () async {
          final api = MockSubjectApi();
          when(() => api.getSubject(1)).thenAnswer(
            (_) async => makeDetail(
              name: '目标番剧', // same as subjectName
              nameCn: '目标番剧',
              aliases: const ['别名1', '别名2', '别名3', '别名4'],
            ),
          );

          container = ProviderContainer(
            overrides: [
              mediaSourcesProvider.overrideWithValue([sourceA]),
              subjectApiProvider.overrideWithValue(api),
            ],
            retry: (retryCount, error) => null,
          );
          addTearDown(container.dispose);

          final sub = container.listen(
            subjectDetailControllerProvider(subjectId: 1),
            (_, _) {},
          );
          addTearDown(sub.close);
          await container.read(
            subjectDetailControllerProvider(subjectId: 1).future,
          );

          when(
            () => sourceA.search(any(), subjectId: 1),
          ).thenAnswer((_) async => []);

          await expectLater(read(), throwsA(isA<MediaNotFoundException>()));

          verify(() => sourceA.search('目标番剧', subjectId: 1)).called(1);
          verify(() => sourceA.search('别名1', subjectId: 1)).called(1);
          verify(() => sourceA.search('别名2', subjectId: 1)).called(1);
          verify(() => sourceA.search('别名3', subjectId: 1)).called(1);
          verifyNever(() => sourceA.search('别名4', subjectId: 1));
        },
      );

      test(
        'does not block or fail when subjectDetailControllerProvider is loading or errored',
        () async {
          final neverCompletes = Completer<SubjectDetail>();
          final api = MockSubjectApi();
          when(
            () => api.getSubject(1),
          ).thenAnswer((_) => neverCompletes.future);

          container = ProviderContainer(
            overrides: [
              mediaSourcesProvider.overrideWithValue([sourceA]),
              subjectApiProvider.overrideWithValue(api),
            ],
            retry: (retryCount, error) => null,
          );
          addTearDown(container.dispose);

          final sub = container.listen(
            subjectDetailControllerProvider(subjectId: 1),
            (_, _) {},
          );
          addTearDown(sub.close);

          when(
            () => sourceA.search('目标番剧', subjectId: 1),
          ).thenAnswer((_) async => [const _FakeCandidate('a', '目标番剧')]);
          when(
            () => sourceA.listEpisodes(any()),
          ).thenAnswer((_) async => [const _FakeEpisode('a', '第1集')]);

          final result = await read();
          expect(result.single.title, '第1集');
        },
      );
    });

    group(
      'UI helper methods (searchSource, bindCandidate, clearManualBinding)',
      () {
        test(
          'searchSource queries the given source and bind/clear invalidates and reloads',
          () async {
            SharedPreferences.setMockInitialValues({});
            addTearDown(() => SharedPreferences.setMockInitialValues({}));
            final prefs = await SharedPreferences.getInstance();
            final storage = SourceOverrideStorage(prefs);

            container = ProviderContainer(
              overrides: [
                mediaSourcesProvider.overrideWithValue([sourceA]),
                sourceOverrideStorageProvider.overrideWith(
                  (ref) async => storage,
                ),
              ],
              retry: (retryCount, error) => null,
            );
            addTearDown(container.dispose);

            final autoCandidate = const _FakeCandidate(
              'a',
              '目标番剧',
              id: 'auto-1',
            );
            final manualCandidate = const _FakeCandidate(
              'a',
              '手动词条',
              id: 'manual-2',
            );

            when(
              () => sourceA.search('目标番剧', subjectId: 1),
            ).thenAnswer((_) async => [autoCandidate]);
            when(
              () => sourceA.listEpisodes(autoCandidate),
            ).thenAnswer((_) async => [const _FakeEpisode('a', '自动第1集')]);
            when(
              () => sourceA.search('自定义词', subjectId: 1),
            ).thenAnswer((_) async => [manualCandidate]);
            when(
              () => sourceA.listEpisodes(manualCandidate),
            ).thenAnswer((_) async => [const _FakeEpisode('a', '手动第1集')]);

            final initial = await read();
            expect(initial.single.title, '自动第1集');

            final notifier = container.read(
              subjectEpisodesControllerProvider(
                subjectId: 1,
                subjectName: '目标番剧',
              ).notifier,
            );

            final hits = await notifier.searchSource(sourceA, '  自定义词  ');
            expect(hits, [manualCandidate]);

            await notifier.bindCandidate(
              sourceId: 'a',
              candidate: manualCandidate,
              customQuery: '自定义词',
            );

            final afterBind = await read();
            expect(afterBind.single.title, '手动第1集');

            await notifier.clearManualBinding('a');
            final afterClear = await read();
            expect(afterClear.single.title, '自动第1集');
          },
        );

        test(
          'setEpisodeOffset updates storage and bumps sourceOverrideVersionProvider',
          () async {
            final storage = SourceOverrideStorage.inMemory();

            container = ProviderContainer(
              overrides: [
                mediaSourcesProvider.overrideWithValue([sourceA]),
                sourceOverrideStorageProvider.overrideWith(
                  (ref) async => storage,
                ),
              ],
              retry: (retryCount, error) => null,
            );
            addTearDown(container.dispose);

            when(
              () => sourceA.search('目标番剧', subjectId: 1),
            ).thenAnswer((_) async => [const _FakeCandidate('a', '目标番剧')]);
            when(
              () => sourceA.listEpisodes(any()),
            ).thenAnswer((_) async => [const _FakeEpisode('a', '第1集')]);

            await read();
            final v0 = container.read(sourceOverrideVersionProvider(1));

            final notifier = container.read(
              subjectEpisodesControllerProvider(
                subjectId: 1,
                subjectName: '目标番剧',
              ).notifier,
            );

            await notifier.setEpisodeOffset('a', 2);
            expect(storage.getEpisodeOffset(1, 'a'), 2);
            expect(
              container.read(sourceOverrideVersionProvider(1)),
              greaterThan(v0),
            );
          },
        );
      },
    );
  });
}
