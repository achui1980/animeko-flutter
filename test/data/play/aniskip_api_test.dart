// test/data/play/aniskip_api_test.dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:animeko_flutter/data/play/aniskip_api.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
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

void main() {
  test(
    'normalizeAniskipEpisodeNumber formats integers and decimals cleanly',
    () {
      expect(normalizeAniskipEpisodeNumber(null), isNull);
      expect(normalizeAniskipEpisodeNumber(0), isNull);
      expect(normalizeAniskipEpisodeNumber(-1), isNull);
      expect(normalizeAniskipEpisodeNumber(double.nan), isNull);
      expect(normalizeAniskipEpisodeNumber(double.infinity), isNull);
      expect(normalizeAniskipEpisodeNumber(1), '1');
      expect(normalizeAniskipEpisodeNumber(12.0), '12');
      expect(normalizeAniskipEpisodeNumber(12.5), '12.5');
      expect(normalizeAniskipEpisodeNumber(12.25), '12.25');
    },
  );

  test(
    'parses op, mixed-ed, and recap intervals and handles 404 as empty list',
    () async {
      var return404 = false;
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((_) {
          if (return404) {
            return ResponseBody.fromString(
              jsonEncode({'found': false, 'results': []}),
              404,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode({
              'found': true,
              'results': [
                {
                  'interval': {'startTime': 42.5, 'endTime': 132.5},
                  'skipType': 'op',
                  'skipId': 'op-uuid',
                  'episodeLength': 1420.0,
                },
                {
                  'interval': {'startTime': 1310.0, 'endTime': 1400.0},
                  'skipType': 'mixed-ed',
                  'skipId': 'ed-uuid',
                  'episodeLength': 1420.0,
                },
                {
                  'interval': {'startTime': 5.0, 'endTime': 40.0},
                  'skipType': 'recap',
                  'skipId': 'recap-uuid',
                  'episodeLength': 1420.0,
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

      final api = AniskipApi(dio: dio);
      final intervals = await api.fetchSkipIntervals(
        malId: 52991,
        episodeNumber: '1',
      );
      expect(intervals, hasLength(3));
      expect(intervals[0].kind, SkipSegmentKind.opening);
      expect(intervals[0].start, const Duration(milliseconds: 42500));
      expect(intervals[1].kind, SkipSegmentKind.ending);
      expect(intervals[2].kind, SkipSegmentKind.recap);

      return404 = true;
      final notFound = await api.fetchSkipIntervals(
        malId: 52991,
        episodeNumber: '99',
      );
      expect(notFound, isEmpty);
    },
  );

  test(
    'maps mixed-op/ed, skips malformed intervals, returns empty on found:false, and rethrows 500',
    () async {
      var statusCode = 200;
      var found = true;
      RequestOptions? capturedOptions;
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options) {
          capturedOptions = options;
          return ResponseBody.fromString(
            jsonEncode({
              'found': found,
              'results': [
                {
                  'interval': {'startTime': 10.0, 'endTime': 100.0},
                  'skipType': 'mixed-op',
                  'skipId': 'mop-1',
                  'episodeLength': 1440,
                },
                {
                  'interval': {'startTime': 1300.0, 'endTime': 1390.0},
                  'skipType': 'ed',
                  'skipId': 'ed-1',
                  'episodeLength': 1440,
                },
                {
                  // Invalid: endTime <= startTime
                  'interval': {'startTime': 100.0, 'endTime': 100.0},
                  'skipType': 'op',
                  'skipId': 'bad-1',
                  'episodeLength': 1440,
                },
                {
                  // Unknown skipType
                  'interval': {'startTime': 200.0, 'endTime': 230.0},
                  'skipType': 'ost',
                  'skipId': 'unknown-1',
                  'episodeLength': 1440,
                },
              ],
            }),
            statusCode,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

      final api = AniskipApi(dio: dio);
      final parsed = await api.fetchSkipIntervals(
        malId: 52991,
        episodeNumber: '12.5',
      );
      expect(capturedOptions?.uri.path, '/v2/skip-times/52991/12.5');
      expect(parsed, hasLength(2));
      expect(parsed[0].kind, SkipSegmentKind.opening);
      expect(parsed[1].kind, SkipSegmentKind.ending);

      found = false;
      expect(
        await api.fetchSkipIntervals(malId: 52991, episodeNumber: '12.5'),
        isEmpty,
      );

      statusCode = 500;
      await expectLater(
        api.fetchSkipIntervals(malId: 52991, episodeNumber: '12.5'),
        throwsA(isA<DioException>()),
      );
    },
  );

  test(
    'rejects negative and non-finite startTime/endTime and sanitizes non-finite episodeLength',
    () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                statusCode: 200,
                data: <String, dynamic>{
                  'found': true,
                  'results': <Map<String, dynamic>>[
                    {
                      'interval': {'startTime': -0.5, 'endTime': 89.5},
                      'skipType': 'op',
                      'skipId': 'neg-start',
                      'episodeLength': 1420.0,
                    },
                    {
                      'interval': {'startTime': double.nan, 'endTime': 90.0},
                      'skipType': 'op',
                      'skipId': 'nan-start',
                      'episodeLength': 1420.0,
                    },
                    {
                      'interval': {
                        'startTime': double.negativeInfinity,
                        'endTime': 90.0,
                      },
                      'skipType': 'op',
                      'skipId': 'neginf-start',
                      'episodeLength': 1420.0,
                    },
                    {
                      'interval': {
                        'startTime': 10.0,
                        'endTime': double.infinity,
                      },
                      'skipType': 'op',
                      'skipId': 'inf-end',
                      'episodeLength': 1420.0,
                    },
                    {
                      'interval': {'startTime': 0.0, 'endTime': 90.0},
                      'skipType': 'op',
                      'skipId': 'valid-zero-start',
                      'episodeLength': double.nan,
                    },
                  ],
                },
              ),
            );
          },
        ),
      );

      final api = AniskipApi(dio: dio);
      final parsed = await api.fetchSkipIntervals(
        malId: 52991,
        episodeNumber: '1',
      );

      expect(parsed, hasLength(1));
      expect(parsed.single.id, 'valid-zero-start');
      expect(parsed.single.start, Duration.zero);
      expect(parsed.single.end, const Duration(seconds: 90));
      expect(parsed.single.episodeLengthSec, 0.0);
    },
  );

  test('aniskipApiProvider constructs an AniskipApi', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(aniskipApiProvider), isA<AniskipApi>());
  });
}
