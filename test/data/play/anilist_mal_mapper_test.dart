// test/data/play/anilist_mal_mapper_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:animeko_flutter/data/play/anilist_mal_mapper.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this._handler);

  final ResponseBody Function(RequestOptions options) _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(Map<String, dynamic> payload, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(payload),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

List<SubjectEpisode> _mainEpisodes(int count) => List.generate(
  count,
  (i) => SubjectEpisode(
    episodeId: i + 1,
    sort: i + 1,
    ep: '${i + 1}',
    type: 'MAIN',
    name: '',
    nameCn: '',
    airdate: '',
  ),
);

void main() {
  test(
    'disambiguates Season 1 vs Season 2 vs ONA using airDate and format',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) {
          return _jsonBody({
            'data': {
              'Page': {
                'media': [
                  {
                    'idMal': 59978,
                    'format': 'TV',
                    'episodes': 24,
                    'startDate': {'year': 2026, 'month': 1, 'day': 16},
                    'title': {
                      'native': '葬送のフリーレン 第2期',
                      'romaji': 'Sousou no Frieren 2nd Season',
                      'english': 'Frieren: Beyond Journey’s End Season 2',
                    },
                    'synonyms': [],
                  },
                  {
                    'idMal': 56885,
                    'format': 'ONA',
                    'episodes': 11,
                    'startDate': {'year': 2023, 'month': 10, 'day': 11},
                    'title': {
                      'native': '葬送のフリーレン ～●●の魔法～',
                      'romaji': 'Sousou no Frieren: ●● no Mahou',
                      'english': null,
                    },
                    'synonyms': [],
                  },
                  {
                    'idMal': 52991,
                    'format': 'TV',
                    'episodes': 28,
                    'startDate': {'year': 2023, 'month': 9, 'day': 29},
                    'title': {
                      'native': '葬送のフリーレン',
                      'romaji': 'Sousou no Frieren',
                      'english': 'Frieren: Beyond Journey’s End',
                    },
                    'synonyms': [],
                  },
                ],
              },
            },
          });
        });

      final mapper = AniListMalMapper(dio: dio);
      final s1 = SubjectDetail(
        id: 400602,
        name: '葬送のフリーレン',
        nameCn: '葬送的芙莉莲',
        summary: '',
        airDate: '2023-09-29',
        tags: const [],
        selfRating: const SelfRating(score: 0, tags: [], isPrivate: false),
        episodes: _mainEpisodes(28),
        platform: 'TV',
      );

      expect(await mapper.resolveMalId(s1), 52991);
    },
  );

  test(
    'falls back to alias search when primary title yields empty and rejects <65 score',
    () async {
      final queries = <String>[];
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          final body = options.data is Map
              ? Map<String, dynamic>.from(options.data as Map)
              : jsonDecode(options.data as String) as Map<String, dynamic>;
          final search = (body['variables'] as Map)['search'] as String;
          queries.add(search);
          if (search == 'Unindexed Original Title') {
            return _jsonBody({
              'data': {
                'Page': {'media': []},
              },
            });
          }
          return _jsonBody({
            'data': {
              'Page': {
                'media': [
                  {
                    'idMal': 12345,
                    'format': 'MOVIE', // Mismatches TV subject -> hard rejected
                    'episodes': 1,
                    'startDate': {'year': 2024, 'month': 4, 'day': 1},
                    'title': {
                      'native': 'Alias Title',
                      'romaji': 'Alias Title',
                      'english': null,
                    },
                    'synonyms': [],
                  },
                ],
              },
            },
          });
        });

      final mapper = AniListMalMapper(dio: dio);
      const subject = SubjectDetail(
        id: 100,
        name: 'Unindexed Original Title',
        nameCn: '中文译名',
        aliases: ['Alias Title'],
        summary: '',
        airDate: '2024-04-01',
        tags: [],
        selfRating: SelfRating(score: 0, tags: [], isPrivate: false),
        platform: 'TV',
      );

      expect(await mapper.resolveMalId(subject), isNull);
      expect(queries, hasLength(2));
    },
  );

  test(
    'uses infobox 话数 fallback when episodes list is null to reach acceptanceScore',
    () async {
      // Partial title (+30) + year/month date without day (+20) + format (+10)
      // = 60 (< 65), so episode match (+5) via infobox 话数 brings score to 65.
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) {
          return _jsonBody({
            'data': {
              'Page': {
                'media': [
                  {
                    'idMal': 77777,
                    'format': 'TV_SHORT',
                    'episodes': 12,
                    'startDate': {'year': 2025, 'month': 7, 'day': null},
                    'title': {
                      'native': 'テストアニメーション',
                      'romaji': 'Tesuto Animeeshon',
                      'english': null,
                    },
                    'synonyms': [],
                  },
                ],
              },
            },
          });
        });

      final mapper = AniListMalMapper(dio: dio);
      const withInfoboxCount = SubjectDetail(
        id: 200,
        name: 'テストアニメーショ', // 9 / 10 chars = 0.9 >= 0.8 -> +30
        nameCn: '',
        summary: '',
        airDate: '2025-07-05',
        tags: [],
        selfRating: SelfRating(score: 0, tags: [], isPrivate: false),
        infobox: SubjectInfobox(
          fields: [
            InfoboxField(
              key: '话数',
              values: [InfoboxValue(v: ' 12 ')],
            ),
          ],
        ),
        platform: 'TV',
      );
      const withoutCount = SubjectDetail(
        id: 201,
        name: 'テストアニメーショ',
        nameCn: '',
        summary: '',
        airDate: '2025-07-05',
        tags: [],
        selfRating: SelfRating(score: 0, tags: [], isPrivate: false),
        platform: 'TV',
      );

      expect(await mapper.resolveMalId(withInfoboxCount), 77777);
      expect(await mapper.resolveMalId(withoutCount), isNull);
    },
  );

  test(
    'throws StateError when HTTP 200 GraphQL payload contains errors without media list',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) {
          return _jsonBody({
            'errors': [
              {'message': 'Too Many Requests.'},
            ],
            'data': null,
          });
        });

      final mapper = AniListMalMapper(dio: dio);
      const subject = SubjectDetail(
        id: 400602,
        name: '葬送のフリーレン',
        nameCn: '葬送的芙莉莲',
        summary: '',
        airDate: '2023-09-29',
        tags: [],
        selfRating: SelfRating(score: 0, tags: [], isPrivate: false),
        platform: 'TV',
      );

      await expectLater(
        mapper.resolveMalId(subject),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('AniList GraphQL returned errors'),
          ),
        ),
      );
    },
  );

  test('aniListMalMapperProvider constructs an AniListMalMapper', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(aniListMalMapperProvider), isA<AniListMalMapper>());
  });
}
