import 'dart:async';

import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/data/subject/collection_type.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_image_cache_repository.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/subject/my_collections_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSubjectApi extends Mock implements SubjectApi {}

class MockSubjectImageCacheRepository extends Mock
    implements SubjectImageCacheRepository {}

class MockBangumiEpisodeCollectionApi extends Mock
    implements BangumiEpisodeCollectionApi {}

void main() {
  late MockSubjectApi api;
  late MockSubjectImageCacheRepository imageCacheRepo;
  late MockBangumiEpisodeCollectionApi bangumiApi;
  late ProviderContainer container;

  setUp(() {
    api = MockSubjectApi();
    imageCacheRepo = MockSubjectImageCacheRepository();
    bangumiApi = MockBangumiEpisodeCollectionApi();
    when(() => imageCacheRepo.getFor(any())).thenAnswer((_) async => {});
    when(() => imageCacheRepo.save(any(), any())).thenAnswer((_) async {});
    when(
      () => bangumiApi.getSubjectCoverUrl(any()),
    ).thenAnswer((_) async => null);
    container = ProviderContainer(
      overrides: [
        subjectApiProvider.overrideWithValue(api),
        subjectImageCacheRepositoryProvider.overrideWithValue(imageCacheRepo),
        bangumiEpisodeCollectionApiProvider.overrideWithValue(bangumiApi),
      ],
      retry: (retryCount, error) => null,
    );
    addTearDown(container.dispose);
  });

  group('build', () {
    test('fetches the first page for the given type at offset 0', () async {
      when(
        () => api.getMyCollections(
          type: CollectionType.doing,
          offset: 0,
          limit: 20,
        ),
      ).thenAnswer(
        (_) async => const PaginatedCollections(
          items: [MyCollectionSubject(subjectId: 1, name: 'A', nameCn: 'A-cn')],
          total: 1,
        ),
      );

      final result = await container.read(
        myCollectionsControllerProvider(type: CollectionType.doing).future,
      );

      expect(result.items, hasLength(1));
      expect(result.items.single.nameCn, 'A-cn');
    });

    test('fetches all types (type: null) at offset 0', () async {
      when(
        () => api.getMyCollections(type: null, offset: 0, limit: 20),
      ).thenAnswer(
        (_) async => const PaginatedCollections(items: [], total: 0),
      );

      final result = await container.read(
        myCollectionsControllerProvider(type: null).future,
      );

      expect(result.items, isEmpty);
    });

    test(
      'hasMore is true when the first page is a full page (== limit)',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => PaginatedCollections(
            items: List.generate(
              20,
              (i) =>
                  MyCollectionSubject(subjectId: i, name: 'A$i', nameCn: 'A$i'),
            ),
            total: 100,
          ),
        );

        final result = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );

        expect(result.hasMore, isTrue);
      },
    );

    test(
      'hasMore is false when the first page is a short page (< limit)',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 1, name: 'A', nameCn: 'A-cn'),
            ],
            total: 1,
          ),
        );

        final result = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );

        expect(result.hasMore, isFalse);
      },
    );
  });

  group('loadMore', () {
    test(
      'fetches the next page using the current length as offset and appends it',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => PaginatedCollections(
            items: List.generate(
              20,
              (i) =>
                  MyCollectionSubject(subjectId: i, name: 'A$i', nameCn: 'A$i'),
            ),
            total: 21,
          ),
        );
        await container.read(
          myCollectionsControllerProvider(type: CollectionType.wish).future,
        );

        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 20,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 20, name: 'B', nameCn: 'B-cn'),
            ],
            total: 21,
          ),
        );

        await container
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.wish,
              ).notifier,
            )
            .loadMore();

        final result = container
            .read(myCollectionsControllerProvider(type: CollectionType.wish))
            .value!;
        expect(result.items, hasLength(21));
        expect(result.items.last.subjectId, 20);
      },
    );

    test(
      'hasMore becomes false once loadMore returns a short/final page',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => PaginatedCollections(
            items: List.generate(
              20,
              (i) =>
                  MyCollectionSubject(subjectId: i, name: 'A$i', nameCn: 'A$i'),
            ),
            total: 21,
          ),
        );
        final firstPage = await container.read(
          myCollectionsControllerProvider(type: CollectionType.wish).future,
        );
        expect(firstPage.hasMore, isTrue);

        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 20,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 20, name: 'B', nameCn: 'B-cn'),
            ],
            total: 21,
          ),
        );

        await container
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.wish,
              ).notifier,
            )
            .loadMore();

        final result = container
            .read(myCollectionsControllerProvider(type: CollectionType.wish))
            .value!;
        expect(result.hasMore, isFalse);
      },
    );

    test(
      'hasMore remains true when loadMore returns another full page',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => PaginatedCollections(
            items: List.generate(
              20,
              (i) =>
                  MyCollectionSubject(subjectId: i, name: 'A$i', nameCn: 'A$i'),
            ),
            total: 100,
          ),
        );
        await container.read(
          myCollectionsControllerProvider(type: CollectionType.wish).future,
        );

        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 20,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => PaginatedCollections(
            items: List.generate(
              20,
              (i) => MyCollectionSubject(
                subjectId: 20 + i,
                name: 'B$i',
                nameCn: 'B$i',
              ),
            ),
            total: 100,
          ),
        );

        await container
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.wish,
              ).notifier,
            )
            .loadMore();

        final result = container
            .read(myCollectionsControllerProvider(type: CollectionType.wish))
            .value!;
        expect(result.hasMore, isTrue);
      },
    );
  });

  group('imageUrls', () {
    test(
      'merges cached image URLs from the repository into the page',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 1, name: 'A', nameCn: 'A-cn'),
            ],
            total: 1,
          ),
        );
        when(
          () => imageCacheRepo.getFor([1]),
        ).thenAnswer((_) async => {1: 'https://example.com/a.jpg'});

        final result = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );

        expect(result.imageUrls, {1: 'https://example.com/a.jpg'});
      },
    );

    test(
      'imageUrls has no entry for subjects without a cached image',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 1, name: 'A', nameCn: 'A-cn'),
            ],
            total: 1,
          ),
        );
        when(() => imageCacheRepo.getFor([1])).thenAnswer((_) async => {});

        final result = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );

        expect(result.imageUrls, isEmpty);
      },
    );

    test(
      "loadMore merges the new page's cached image URLs on top of the existing ones",
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 1, name: 'A', nameCn: 'A-cn'),
            ],
            total: 2,
          ),
        );
        when(
          () => imageCacheRepo.getFor([1]),
        ).thenAnswer((_) async => {1: 'https://example.com/a.jpg'});
        await container.read(
          myCollectionsControllerProvider(type: CollectionType.wish).future,
        );

        when(
          () => api.getMyCollections(
            type: CollectionType.wish,
            offset: 1,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 2, name: 'B', nameCn: 'B-cn'),
            ],
            total: 2,
          ),
        );
        when(
          () => imageCacheRepo.getFor([2]),
        ).thenAnswer((_) async => {2: 'https://example.com/b.jpg'});

        await container
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.wish,
              ).notifier,
            )
            .loadMore();

        final result = container
            .read(myCollectionsControllerProvider(type: CollectionType.wish))
            .value!;
        expect(result.imageUrls, {
          1: 'https://example.com/a.jpg',
          2: 'https://example.com/b.jpg',
        });
      },
    );

    test(
      'build does not fail the whole page load when the image cache read throws',
      () async {
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer(
          (_) async => const PaginatedCollections(
            items: [
              MyCollectionSubject(subjectId: 1, name: 'A', nameCn: 'A-cn'),
            ],
            total: 1,
          ),
        );
        when(
          () => imageCacheRepo.getFor([1]),
        ).thenThrow(Exception('disk full'));

        final result = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );

        expect(result.items, hasLength(1));
        expect(result.imageUrls, isEmpty);
      },
    );

    test(
      'backfills missing covers via BangumiEpisodeCollectionApi, saves to cache, and updates state with max concurrency 3',
      () async {
        final items = [
          for (var i = 1; i <= 6; i++)
            MyCollectionSubject(subjectId: i, name: 'S$i', nameCn: 'S$i'),
        ];
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer((_) async => PaginatedCollections(items: items, total: 6));
        when(
          () => imageCacheRepo.getFor([1, 2, 3, 4, 5, 6]),
        ).thenAnswer((_) async => {1: 'https://cached.example/1.jpg'});

        var inFlight = 0;
        var maxObservedInFlight = 0;
        final completers = <int, Completer<String?>>{
          for (var i = 2; i <= 6; i++) i: Completer<String?>(),
        };

        when(() => bangumiApi.getSubjectCoverUrl(any())).thenAnswer((inv) {
          final id = inv.positionalArguments.first as int;
          inFlight++;
          if (inFlight > maxObservedInFlight) {
            maxObservedInFlight = inFlight;
          }
          return completers[id]!.future.whenComplete(() {
            inFlight--;
          });
        });

        final sub = container.listen(
          myCollectionsControllerProvider(type: CollectionType.doing),
          (_, _) {},
        );
        addTearDown(sub.close);

        final initial = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );
        expect(initial.imageUrls, {1: 'https://cached.example/1.jpg'});

        // Let microtasks start the worker pool.
        await Future<void>.delayed(Duration.zero);
        expect(maxObservedInFlight, 3);
        verifyNever(() => bangumiApi.getSubjectCoverUrl(1));

        for (var i = 2; i <= 6; i++) {
          completers[i]!.complete('https://bgm.tv/cover/$i.jpg');
          await Future<void>.delayed(Duration.zero);
        }
        await Future<void>.delayed(Duration.zero);

        expect(maxObservedInFlight, lessThanOrEqualTo(3));
        for (var i = 2; i <= 6; i++) {
          verify(
            () => imageCacheRepo.save(i, 'https://bgm.tv/cover/$i.jpg'),
          ).called(1);
        }

        final updated = container
            .read(myCollectionsControllerProvider(type: CollectionType.doing))
            .value!;
        expect(updated.imageUrls, {
          1: 'https://cached.example/1.jpg',
          2: 'https://bgm.tv/cover/2.jpg',
          3: 'https://bgm.tv/cover/3.jpg',
          4: 'https://bgm.tv/cover/4.jpg',
          5: 'https://bgm.tv/cover/5.jpg',
          6: 'https://bgm.tv/cover/6.jpg',
        });
      },
    );
  });

  group('mutations (updateSubjectStatus & removeSubject)', () {
    test(
      'updateSubjectStatus calls updateCollection and invalidates both current and target type providers',
      () async {
        var doingCalls = 0;
        var doneCalls = 0;
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer((_) async {
          doingCalls++;
          return PaginatedCollections(
            items: doingCalls == 1
                ? const [
                    MyCollectionSubject(subjectId: 42, name: 'A', nameCn: 'A'),
                  ]
                : const [],
            total: doingCalls == 1 ? 1 : 0,
          );
        });
        when(
          () => api.getMyCollections(
            type: CollectionType.done,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer((_) async {
          doneCalls++;
          return PaginatedCollections(
            items: doneCalls == 1
                ? const []
                : const [
                    MyCollectionSubject(subjectId: 42, name: 'A', nameCn: 'A'),
                  ],
            total: doneCalls == 1 ? 0 : 1,
          );
        });
        when(
          () => api.updateCollection(42, collectionType: CollectionType.done),
        ).thenAnswer((_) async {});

        final subDoing = container.listen(
          myCollectionsControllerProvider(type: CollectionType.doing),
          (_, _) {},
        );
        final subDone = container.listen(
          myCollectionsControllerProvider(type: CollectionType.done),
          (_, _) {},
        );
        addTearDown(() {
          subDoing.close();
          subDone.close();
        });

        await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );
        await container.read(
          myCollectionsControllerProvider(type: CollectionType.done).future,
        );
        expect(doingCalls, 1);
        expect(doneCalls, 1);

        await container
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.doing,
              ).notifier,
            )
            .updateSubjectStatus(42, CollectionType.done);

        final nextDoing = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );
        final nextDone = await container.read(
          myCollectionsControllerProvider(type: CollectionType.done).future,
        );

        verify(
          () => api.updateCollection(42, collectionType: CollectionType.done),
        ).called(1);
        expect(doingCalls, 2);
        expect(doneCalls, 2);
        expect(nextDoing.items, isEmpty);
        expect(nextDone.items.single.subjectId, 42);
      },
    );

    test(
      'updateSubjectStatus rethrows on API failure without invalidating caches',
      () async {
        var doingCalls = 0;
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer((_) async {
          doingCalls++;
          return const PaginatedCollections(
            items: [MyCollectionSubject(subjectId: 42, name: 'A', nameCn: 'A')],
            total: 1,
          );
        });
        when(
          () => api.updateCollection(42, collectionType: CollectionType.done),
        ).thenThrow(Exception('network down'));

        await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );
        expect(doingCalls, 1);

        await expectLater(
          container
              .read(
                myCollectionsControllerProvider(
                  type: CollectionType.doing,
                ).notifier,
              )
              .updateSubjectStatus(42, CollectionType.done),
          throwsException,
        );
        expect(doingCalls, 1);
      },
    );

    test(
      'removeSubject calls deleteCollection and invalidates current type provider',
      () async {
        var doingCalls = 0;
        when(
          () => api.getMyCollections(
            type: CollectionType.doing,
            offset: 0,
            limit: 20,
          ),
        ).thenAnswer((_) async {
          doingCalls++;
          return PaginatedCollections(
            items: doingCalls == 1
                ? const [
                    MyCollectionSubject(subjectId: 99, name: 'Z', nameCn: 'Z'),
                  ]
                : const [],
            total: doingCalls == 1 ? 1 : 0,
          );
        });
        when(() => api.deleteCollection(99)).thenAnswer((_) async {});

        final sub = container.listen(
          myCollectionsControllerProvider(type: CollectionType.doing),
          (_, _) {},
        );
        addTearDown(sub.close);

        await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );
        expect(doingCalls, 1);

        await container
            .read(
              myCollectionsControllerProvider(
                type: CollectionType.doing,
              ).notifier,
            )
            .removeSubject(99);

        final next = await container.read(
          myCollectionsControllerProvider(type: CollectionType.doing).future,
        );
        verify(() => api.deleteCollection(99)).called(1);
        expect(doingCalls, 2);
        expect(next.items, isEmpty);
      },
    );
  });
}
