// lib/data/play/aniskip_api.dart
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'aniskip_api.g.dart';

String? normalizeAniskipEpisodeNumber(num? sort) {
  if (sort == null) return null;
  final value = sort.toDouble();
  if (!value.isFinite || value <= 0) return null;
  if (value == value.roundToDouble()) {
    return value.toInt().toString();
  }
  return value
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

class AniskipApi {
  AniskipApi({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://api.aniskip.com',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            ),
          );

  final Dio _dio;

  Future<List<CloudSkipInterval>> fetchSkipIntervals({
    required int malId,
    required String episodeNumber,
  }) async {
    final encodedEpisode = Uri.encodeComponent(episodeNumber);
    final url =
        '/v2/skip-times/$malId/$encodedEpisode'
        '?types[]=op&types[]=mixed-op&types[]=ed&types[]=mixed-ed&types[]=recap'
        '&episodeLength=0';

    try {
      final response = await _dio.get<Map<String, dynamic>>(
        url,
        options: Options(
          validateStatus: (status) =>
              status != null &&
              ((status >= 200 && status < 300) || status == 404),
        ),
      );
      if (response.statusCode == 404) return const [];
      final data = response.data;
      if (data == null || data['found'] != true) return const [];
      final rawResults = data['results'];
      if (rawResults is! List) return const [];

      final intervals = <CloudSkipInterval>[];
      for (final raw in rawResults) {
        if (raw is! Map) continue;
        final intervalMap = raw['interval'];
        if (intervalMap is! Map) continue;
        final startSec = (intervalMap['startTime'] as num?)?.toDouble();
        final endSec = (intervalMap['endTime'] as num?)?.toDouble();
        if (startSec == null ||
            endSec == null ||
            !startSec.isFinite ||
            !endSec.isFinite ||
            startSec < 0 ||
            endSec <= startSec) {
          continue;
        }

        final skipType = (raw['skipType'] as String?)?.toLowerCase() ?? '';
        final kind = switch (skipType) {
          'op' || 'mixed-op' => SkipSegmentKind.opening,
          'ed' || 'mixed-ed' => SkipSegmentKind.ending,
          'recap' => SkipSegmentKind.recap,
          _ => null,
        };
        if (kind == null) continue;

        final rawEpisodeLength = (raw['episodeLength'] as num?)?.toDouble();
        final episodeLengthSec =
            rawEpisodeLength != null &&
                rawEpisodeLength.isFinite &&
                rawEpisodeLength > 0
            ? rawEpisodeLength
            : 0.0;

        intervals.add(
          CloudSkipInterval(
            id: (raw['skipId'] as String?) ?? '',
            kind: kind,
            start: Duration(milliseconds: (startSec * 1000).round()),
            end: Duration(milliseconds: (endSec * 1000).round()),
            episodeLengthSec: episodeLengthSec,
          ),
        );
      }
      return intervals;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const [];
      rethrow;
    }
  }
}

@riverpod
AniskipApi aniskipApi(Ref ref) {
  return AniskipApi();
}
