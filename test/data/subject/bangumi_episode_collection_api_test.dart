import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockDio extends Mock implements Dio {}

void main() {
  late MockDio dio;
  late BangumiEpisodeCollectionApi api;

  setUpAll(() {
    registerFallbackValue(Options());
  });

  setUp(() {
    dio = MockDio();
    api = BangumiEpisodeCollectionApi(dio: dio);
  });

  Response<Map<String, dynamic>> jsonResponse(
    String path,
    Map<String, dynamic> data, {
    int statusCode = 200,
  }) {
    return Response<Map<String, dynamic>>(
      data: data,
      statusCode: statusCode,
      requestOptions: RequestOptions(path: path),
    );
  }

  Response<void> emptyResponse(String path, {int statusCode = 204}) {
    return Response<void>(
      statusCode: statusCode,
      requestOptions: RequestOptions(path: path),
    );
  }

  group('EpisodeWatchStatus', () {
    test('maps Bangumi EpisodeCollectionType integer codes 0..3', () {
      expect(EpisodeWatchStatus.unwatched.code, 0);
      expect(EpisodeWatchStatus.wish.code, 1);
      expect(EpisodeWatchStatus.watched.code, 2);
      expect(EpisodeWatchStatus.dropped.code, 3);

      expect(EpisodeWatchStatus.fromCode(0), EpisodeWatchStatus.unwatched);
      expect(EpisodeWatchStatus.fromCode(1), EpisodeWatchStatus.wish);
      expect(EpisodeWatchStatus.fromCode(2), EpisodeWatchStatus.watched);
      expect(EpisodeWatchStatus.fromCode(3), EpisodeWatchStatus.dropped);
      expect(EpisodeWatchStatus.fromCode(99), EpisodeWatchStatus.unwatched);
      expect(EpisodeWatchStatus.fromCode(null), EpisodeWatchStatus.unwatched);
    });
  });

  group('default Dio configuration & provider', () {
    test(
      'default client targets https://api.bgm.tv with User-Agent header',
      () {
        final defaultClient = BangumiEpisodeCollectionApi();
        expect(defaultClient.baseUrl, 'https://api.bgm.tv');
        expect(defaultClient.userAgent, 'achui1980/animeko-flutter');
      },
    );

    test('bangumiEpisodeCollectionApiProvider exposes singleton client', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final client = container.read(bangumiEpisodeCollectionApiProvider);
      expect(client, isA<BangumiEpisodeCollectionApi>());
      expect(client.baseUrl, 'https://api.bgm.tv');
    });
  });

  group('getSubjectEpisodeStatuses', () {
    test(
      'fetches single page with Bearer token and maps episode statuses',
      () async {
        Options? capturedOptions;
        when(
          () => dio.get<Map<String, dynamic>>(
            '/v0/users/-/collections/302286/episodes',
            queryParameters: {'limit': 200, 'offset': 0},
            options: any(named: 'options'),
          ),
        ).thenAnswer((invocation) async {
          capturedOptions = invocation.namedArguments[#options] as Options?;
          return jsonResponse('/v0/users/-/collections/302286/episodes', {
            'total': 3,
            'limit': 200,
            'offset': 0,
            'data': [
              {
                'episode': {'id': 1001, 'sort': 1},
                'type': 2,
              },
              {
                'episode': {'id': 1002, 'sort': 2},
                'type': 1,
              },
              {
                'episode': {'id': 1003, 'sort': 3},
                'type': 3,
              },
            ],
          });
        });

        final statuses = await api.getSubjectEpisodeStatuses(
          302286,
          bangumiAccessToken: 'bgm_tok_123',
        );

        expect(
          capturedOptions?.headers?['Authorization'],
          'Bearer bgm_tok_123',
        );
        expect(statuses, {
          1001: EpisodeWatchStatus.watched,
          1002: EpisodeWatchStatus.wish,
          1003: EpisodeWatchStatus.dropped,
        });
      },
    );

    test('paginates automatically when total exceeds 200', () async {
      final firstPageData = List.generate(
        200,
        (i) => {
          'episode': {'id': 1000 + i},
          'type': 2,
        },
      );
      final secondPageData = [
        {
          'episode': {'id': 1200},
          'type': 1,
        },
        {
          'episode': {'id': 1201},
          'type': 0,
        },
      ];

      when(
        () => dio.get<Map<String, dynamic>>(
          '/v0/users/-/collections/400/episodes',
          queryParameters: {'limit': 200, 'offset': 0},
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => jsonResponse('/v0/users/-/collections/400/episodes', {
          'total': 202,
          'limit': 200,
          'offset': 0,
          'data': firstPageData,
        }),
      );

      when(
        () => dio.get<Map<String, dynamic>>(
          '/v0/users/-/collections/400/episodes',
          queryParameters: {'limit': 200, 'offset': 200},
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => jsonResponse('/v0/users/-/collections/400/episodes', {
          'total': 202,
          'limit': 200,
          'offset': 200,
          'data': secondPageData,
        }),
      );

      final statuses = await api.getSubjectEpisodeStatuses(
        400,
        bangumiAccessToken: 'tok',
      );

      expect(statuses.length, 202);
      expect(statuses[1000], EpisodeWatchStatus.watched);
      expect(statuses[1199], EpisodeWatchStatus.watched);
      expect(statuses[1200], EpisodeWatchStatus.wish);
      expect(statuses[1201], EpisodeWatchStatus.unwatched);
    });

    test(
      'returns empty map when Bangumi returns 404 (subject not collected)',
      () async {
        final reqOpts = RequestOptions(
          path: '/v0/users/-/collections/999/episodes',
        );
        when(
          () => dio.get<Map<String, dynamic>>(
            '/v0/users/-/collections/999/episodes',
            queryParameters: any(named: 'queryParameters'),
            options: any(named: 'options'),
          ),
        ).thenThrow(
          DioException(
            requestOptions: reqOpts,
            response: Response<Map<String, dynamic>>(
              statusCode: 404,
              requestOptions: reqOpts,
            ),
            type: DioExceptionType.badResponse,
          ),
        );

        final statuses = await api.getSubjectEpisodeStatuses(
          999,
          bangumiAccessToken: 'tok',
        );

        expect(statuses, isEmpty);
      },
    );

    test('rethrows non-404 DioException', () async {
      final reqOpts = RequestOptions(
        path: '/v0/users/-/collections/999/episodes',
      );
      when(
        () => dio.get<Map<String, dynamic>>(
          '/v0/users/-/collections/999/episodes',
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenThrow(
        DioException(
          requestOptions: reqOpts,
          response: Response<Map<String, dynamic>>(
            statusCode: 500,
            requestOptions: reqOpts,
          ),
          type: DioExceptionType.badResponse,
        ),
      );

      expect(
        () => api.getSubjectEpisodeStatuses(999, bangumiAccessToken: 'tok'),
        throwsA(isA<DioException>()),
      );
    });
  });

  group('putEpisodeStatus', () {
    test(
      'sends PUT /v0/users/-/collections/-/episodes/{id} with type code and Bearer token',
      () async {
        Options? capturedOptions;
        when(
          () => dio.put<void>(
            '/v0/users/-/collections/-/episodes/1127992',
            data: {'type': 2},
            options: any(named: 'options'),
          ),
        ).thenAnswer((invocation) async {
          capturedOptions = invocation.namedArguments[#options] as Options?;
          return emptyResponse('/v0/users/-/collections/-/episodes/1127992');
        });

        await api.putEpisodeStatus(
          1127992,
          EpisodeWatchStatus.watched,
          bangumiAccessToken: 'bgm_tok_put',
        );

        expect(
          capturedOptions?.headers?['Authorization'],
          'Bearer bgm_tok_put',
        );
        verify(
          () => dio.put<void>(
            '/v0/users/-/collections/-/episodes/1127992',
            data: {'type': 2},
            options: any(named: 'options'),
          ),
        ).called(1);
      },
    );
  });

  group('patchBatchEpisodeStatus', () {
    test(
      'sends PATCH /v0/users/-/collections/{subjectId}/episodes with episode_id list and type',
      () async {
        Options? capturedOptions;
        when(
          () => dio.patch<void>(
            '/v0/users/-/collections/302286/episodes',
            data: {
              'episode_id': [101, 102, 103],
              'type': 2,
            },
            options: any(named: 'options'),
          ),
        ).thenAnswer((invocation) async {
          capturedOptions = invocation.namedArguments[#options] as Options?;
          return emptyResponse('/v0/users/-/collections/302286/episodes');
        });

        await api.patchBatchEpisodeStatus(
          302286,
          [101, 102, 103],
          EpisodeWatchStatus.watched,
          bangumiAccessToken: 'bgm_tok_patch',
        );

        expect(
          capturedOptions?.headers?['Authorization'],
          'Bearer bgm_tok_patch',
        );
        verify(
          () => dio.patch<void>(
            '/v0/users/-/collections/302286/episodes',
            data: {
              'episode_id': [101, 102, 103],
              'type': 2,
            },
            options: any(named: 'options'),
          ),
        ).called(1);
      },
    );
  });

  group('getSubjectCoverUrl', () {
    test(
      'prefers common, falling back to large then medium without auth token',
      () async {
        when(
          () => dio.get<Map<String, dynamic>>('/v0/subjects/400602'),
        ).thenAnswer(
          (_) async => jsonResponse('/v0/subjects/400602', {
            'id': 400602,
            'images': {
              'common': 'https://lain.bgm.tv/r/400/pic/cover/l/common.jpg',
              'large': 'https://lain.bgm.tv/pic/cover/l/large.jpg',
              'medium': 'https://lain.bgm.tv/r/800/pic/cover/l/medium.jpg',
            },
          }),
        );

        expect(
          await api.getSubjectCoverUrl(400602),
          'https://lain.bgm.tv/r/400/pic/cover/l/common.jpg',
        );
      },
    );

    test(
      'falls back to large then medium when common is empty or absent',
      () async {
        when(
          () => dio.get<Map<String, dynamic>>('/v0/subjects/101'),
        ).thenAnswer(
          (_) async => jsonResponse('/v0/subjects/101', {
            'id': 101,
            'images': {
              'common': '',
              'large': 'https://lain.bgm.tv/pic/cover/l/large.jpg',
              'medium': 'https://lain.bgm.tv/r/800/pic/cover/l/medium.jpg',
            },
          }),
        );
        when(
          () => dio.get<Map<String, dynamic>>('/v0/subjects/102'),
        ).thenAnswer(
          (_) async => jsonResponse('/v0/subjects/102', {
            'id': 102,
            'images': {
              'medium': 'https://lain.bgm.tv/r/800/pic/cover/l/medium.jpg',
            },
          }),
        );

        expect(
          await api.getSubjectCoverUrl(101),
          'https://lain.bgm.tv/pic/cover/l/large.jpg',
        );
        expect(
          await api.getSubjectCoverUrl(102),
          'https://lain.bgm.tv/r/800/pic/cover/l/medium.jpg',
        );
      },
    );

    test('returns null on 404 or missing images', () async {
      final reqOpts = RequestOptions(path: '/v0/subjects/404');
      when(() => dio.get<Map<String, dynamic>>('/v0/subjects/404')).thenThrow(
        DioException(
          requestOptions: reqOpts,
          response: Response<Map<String, dynamic>>(
            statusCode: 404,
            requestOptions: reqOpts,
          ),
          type: DioExceptionType.badResponse,
        ),
      );

      expect(await api.getSubjectCoverUrl(404), isNull);
    });
  });
}
