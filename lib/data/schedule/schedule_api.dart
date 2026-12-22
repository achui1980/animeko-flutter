// lib/data/schedule/schedule_api.dart
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api_client.dart';
import 'schedule_models.dart';
import 'season_models.dart';

part 'schedule_api.g.dart';

/// GET /v1/schedule/airing -- public endpoint, no auth required.
///
/// NOTE: the `today` (`YYYY-MM-DD`) and `timeZone` (`+HH:MM`) query param
/// formats are an unverified assumption about the real server -- they are
/// not confirmed against any spec in this repo. Adjust if the live API
/// disagrees.
class ScheduleApi {
  ScheduleApi(this._dio);
  final Dio _dio;

  Future<LatestAiringSchedule> getLatestAiringSchedule({
    required String today,
    required String timeZone,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/schedule/airing',
      queryParameters: {'today': today, 'timeZone': timeZone},
    );
    return LatestAiringSchedule.fromJson(response.data!);
  }

  /// GET /v1/schedule/seasons -- available quarterly seasons.
  Future<List<SeasonInfo>> getSeasonList() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/schedule/seasons',
    );
    final rawList = response.data?['list'] as List<dynamic>? ?? const [];
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(SeasonInfo.fromJson)
        .toList(growable: false);
  }

  /// GET /v1/schedule/season/{seasonId} -- anime broadcast entries in a season.
  Future<List<SeasonAnimeEntry>> getSeasonAnimes(String seasonId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/schedule/season/$seasonId',
    );
    final rawList = response.data?['list'] as List<dynamic>? ?? const [];
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(SeasonAnimeEntry.fromJson)
        .toList(growable: false);
  }
}

@riverpod
ScheduleApi scheduleApi(Ref ref) => ScheduleApi(ref.watch(dioProvider));
