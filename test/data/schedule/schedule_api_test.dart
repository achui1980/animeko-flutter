import 'package:animeko_flutter/data/schedule/schedule_api.dart';
import 'package:animeko_flutter/data/schedule/season_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class MockDio extends Mock implements Dio {}

void main() {
  late MockDio dio;
  late ScheduleApi api;

  setUp(() {
    dio = MockDio();
    api = ScheduleApi(dio);
  });

  Response<Map<String, dynamic>> jsonResponse(Map<String, dynamic> data) {
    return Response(
      data: data,
      requestOptions: RequestOptions(path: '/v1/schedule/airing'),
      statusCode: 200,
    );
  }

  test(
    'getLatestAiringSchedule sends today and timeZone as query params',
    () async {
      when(
        () => dio.get<Map<String, dynamic>>(
          any(),
          queryParameters: any(named: 'queryParameters'),
        ),
      ).thenAnswer((_) async => jsonResponse({'list': <dynamic>[]}));

      await api.getLatestAiringSchedule(
        today: '2026-08-28',
        timeZone: '+08:00',
      );

      verify(
        () => dio.get<Map<String, dynamic>>(
          '/v1/schedule/airing',
          queryParameters: {'today': '2026-08-28', 'timeZone': '+08:00'},
        ),
      ).called(1);
    },
  );

  test('parses a date-grouped schedule with nested subject/episode', () async {
    when(
      () => dio.get<Map<String, dynamic>>(
        any(),
        queryParameters: any(named: 'queryParameters'),
      ),
    ).thenAnswer(
      (_) async => jsonResponse({
        'list': [
          {
            'date': '2026-08-28',
            'list': [
              {
                'subject': {
                  'subjectId': 100,
                  'name': 'Frieren',
                  'nameCn': '芙莉莲',
                  'imageLarge': 'https://example.com/f.jpg',
                },
                'episode': {
                  'episodeId': 1000,
                  'name': 'Ep 1',
                  'nameCn': '第1话',
                  'airDate': '2026-08-28',
                  'sort': '1',
                },
                'airingTime': '2026-08-28T22:00:00Z',
              },
            ],
          },
        ],
      }),
    );

    final result = await api.getLatestAiringSchedule(
      today: '2026-08-28',
      timeZone: '+08:00',
    );

    expect(result.list, hasLength(1));
    expect(result.list.single.date, '2026-08-28');
    expect(result.list.single.list.single.subject.subjectId, 100);
    expect(result.list.single.list.single.subject.nameCn, '芙莉莲');
    expect(result.list.single.list.single.episode.sort, '1');
    expect(result.list.single.list.single.airingTime, '2026-08-28T22:00:00Z');
  });

  test('scheduleApiProvider builds a ScheduleApi backed by dioProvider', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final api = container.read(scheduleApiProvider);
    expect(api, isA<ScheduleApi>());
  });

  group('AnimeSeason and SeasonInfo models', () {
    test('parses season wire values case-insensitively and formats labels', () {
      expect(AnimeSeason.fromWire('WINTER'), AnimeSeason.winter);
      expect(AnimeSeason.fromWire('spring'), AnimeSeason.spring);
      expect(AnimeSeason.fromWire('Summer'), AnimeSeason.summer);
      expect(AnimeSeason.fromWire('AUTUMN'), AnimeSeason.autumn);

      expect(AnimeSeason.winter.label, '1月冬番');
      expect(AnimeSeason.spring.label, '4月春番');
      expect(AnimeSeason.summer.label, '7月夏番');
      expect(AnimeSeason.autumn.label, '10月秋番');

      const info = SeasonInfo(
        year: 2026,
        season: AnimeSeason.autumn,
        id: '2026q4',
      );
      expect(info.displayLabel, '2026年 · 10月秋番');
      expect(info.shortLabel, '2026年10月');
    });

    test('computes airDates filter ranges for all four seasons', () {
      expect(
        const SeasonInfo(
          year: 2026,
          season: AnimeSeason.winter,
          id: '2026q1',
        ).airDatesFilter,
        ['>=2026-01-01', '<2026-04-01'],
      );
      expect(
        const SeasonInfo(
          year: 2026,
          season: AnimeSeason.spring,
          id: '2026q2',
        ).airDatesFilter,
        ['>=2026-04-01', '<2026-07-01'],
      );
      expect(
        const SeasonInfo(
          year: 2026,
          season: AnimeSeason.summer,
          id: '2026q3',
        ).airDatesFilter,
        ['>=2026-07-01', '<2026-10-01'],
      );
      expect(
        const SeasonInfo(
          year: 2026,
          season: AnimeSeason.autumn,
          id: '2026q4',
        ).airDatesFilter,
        ['>=2026-10-01', '<2027-01-01'],
      );
    });
  });

  group('season endpoints', () {
    test(
      'getSeasonList fetches GET /v1/schedule/seasons and parses list',
      () async {
        when(
          () => dio.get<Map<String, dynamic>>('/v1/schedule/seasons'),
        ).thenAnswer(
          (_) async => jsonResponse({
            'list': [
              {'year': 2026, 'season': 'AUTUMN', 'id': '2026q4'},
              {'year': 2026, 'season': 'SUMMER', 'id': '2026q3'},
            ],
          }),
        );

        final seasons = await api.getSeasonList();

        expect(seasons, hasLength(2));
        expect(seasons[0].year, 2026);
        expect(seasons[0].season, AnimeSeason.autumn);
        expect(seasons[0].id, '2026q4');
        expect(seasons[1].season, AnimeSeason.summer);
      },
    );

    test(
      'getSeasonAnimes fetches GET /v1/schedule/season/:id and parses entries',
      () async {
        when(
          () => dio.get<Map<String, dynamic>>('/v1/schedule/season/2026q4'),
        ).thenAnswer(
          (_) async => jsonResponse({
            'seasonId': {'year': 2026, 'season': 'AUTUMN', 'id': '2026q4'},
            'list': [
              {
                'bangumiId': 616694,
                'name': '鳴海の平日',
                'aliases': ['怪兽8号 鸣海的平日', 'Kaiju No. 8'],
                'begin': '2026-09-05T12:00:00Z',
                'mikanId': 4121,
              },
              {'bangumiId': null, 'name': 'Unknown Entry'},
            ],
          }),
        );

        final entries = await api.getSeasonAnimes('2026q4');

        expect(entries, hasLength(2));
        expect(entries[0].bangumiId, 616694);
        expect(entries[0].name, '鳴海の平日');
        expect(entries[0].aliases, ['怪兽8号 鸣海的平日', 'Kaiju No. 8']);
        expect(entries[0].begin, DateTime.utc(2026, 9, 5, 12));
        expect(entries[0].mikanId, 4121);
        expect(entries[1].bangumiId, isNull);
        expect(entries[1].aliases, isEmpty);
        expect(entries[1].begin, isNull);
        expect(entries[1].mikanId, isNull);
      },
    );
  });
}
