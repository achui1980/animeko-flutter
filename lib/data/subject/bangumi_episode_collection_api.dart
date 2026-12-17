import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'bangumi_episode_collection_api.g.dart';

const String _bangumiBaseUrl = 'https://api.bgm.tv';
const String _bangumiUserAgent = 'achui1980/animeko-flutter';
const Duration _connectTimeout = Duration(seconds: 15);
const Duration _receiveTimeout = Duration(seconds: 15);
const int _pageLimit = 200;

/// Bangumi official v0 `EpisodeCollectionType`:
/// `0` = 未收藏, `1` = 想看, `2` = 看过, `3` = 抛弃.
enum EpisodeWatchStatus {
  unwatched(0),
  wish(1),
  watched(2),
  dropped(3);

  const EpisodeWatchStatus(this.code);

  final int code;

  static EpisodeWatchStatus fromCode(int? code) {
    return switch (code) {
      1 => EpisodeWatchStatus.wish,
      2 => EpisodeWatchStatus.watched,
      3 => EpisodeWatchStatus.dropped,
      _ => EpisodeWatchStatus.unwatched,
    };
  }
}

/// Client for Bangumi's official v0 API (`https://api.bgm.tv`) for per-episode
/// watch progress ("点格子") and public subject cover lookup.
class BangumiEpisodeCollectionApi {
  BangumiEpisodeCollectionApi({Dio? dio})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: _bangumiBaseUrl,
              connectTimeout: _connectTimeout,
              receiveTimeout: _receiveTimeout,
              headers: const {'User-Agent': _bangumiUserAgent},
            ),
          );

  final Dio _dio;
  final bool _ownsDio;

  String get baseUrl => _dio.options.baseUrl;

  String? get userAgent => _dio.options.headers['User-Agent'] as String?;

  void close() {
    if (_ownsDio) {
      _dio.close();
    }
  }

  Options _authOptions(String bangumiAccessToken) {
    return Options(headers: {'Authorization': 'Bearer $bangumiAccessToken'});
  }

  /// Fetches the authenticated user's episode collection statuses for
  /// [subjectId], auto-paginating in pages of 200.
  ///
  /// Returns an empty map `{}` when Bangumi responds with HTTP 404 (meaning
  /// the user has not collected this subject yet).
  Future<Map<int, EpisodeWatchStatus>> getSubjectEpisodeStatuses(
    int subjectId, {
    required String bangumiAccessToken,
  }) async {
    final result = <int, EpisodeWatchStatus>{};
    var offset = 0;

    while (true) {
      final Response<Map<String, dynamic>> response;
      try {
        response = await _dio.get<Map<String, dynamic>>(
          '/v0/users/-/collections/$subjectId/episodes',
          queryParameters: {'limit': _pageLimit, 'offset': offset},
          options: _authOptions(bangumiAccessToken),
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 404) {
          return <int, EpisodeWatchStatus>{};
        }
        rethrow;
      }

      final body = response.data;
      if (body == null) break;

      final data = body['data'];
      if (data is! List || data.isEmpty) break;

      for (final rawItem in data) {
        if (rawItem is! Map) continue;
        final episode = rawItem['episode'];
        final episodeId = episode is Map ? _asInt(episode['id']) : null;
        if (episodeId == null) continue;
        final typeCode = _asInt(rawItem['type']);
        result[episodeId] = EpisodeWatchStatus.fromCode(typeCode);
      }

      offset += data.length;
      final total = _asInt(body['total']);
      if (total != null) {
        if (offset >= total) break;
      } else if (data.length < _pageLimit) {
        break;
      }
    }

    return result;
  }

  /// Updates a single episode's watch status (`PUT /v0/users/-/collections/-/episodes/{episode_id}`).
  Future<void> putEpisodeStatus(
    int episodeId,
    EpisodeWatchStatus status, {
    required String bangumiAccessToken,
  }) async {
    await _dio.put<void>(
      '/v0/users/-/collections/-/episodes/$episodeId',
      data: {'type': status.code},
      options: _authOptions(bangumiAccessToken),
    );
  }

  /// Batch-updates multiple episodes of [subjectId] in one call
  /// (`PATCH /v0/users/-/collections/{subject_id}/episodes`).
  Future<void> patchBatchEpisodeStatus(
    int subjectId,
    List<int> episodeIds,
    EpisodeWatchStatus status, {
    required String bangumiAccessToken,
  }) async {
    if (episodeIds.isEmpty) return;
    await _dio.patch<void>(
      '/v0/users/-/collections/$subjectId/episodes',
      data: {'episode_id': episodeIds, 'type': status.code},
      options: _authOptions(bangumiAccessToken),
    );
  }

  /// Public lookup (`GET /v0/subjects/{subject_id}`, no auth required) that
  /// extracts `images['common'] ?? images['large'] ?? images['medium']`.
  Future<String?> getSubjectCoverUrl(int subjectId) async {
    final Response<Map<String, dynamic>> response;
    try {
      response = await _dio.get<Map<String, dynamic>>(
        '/v0/subjects/$subjectId',
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return null;
      }
      rethrow;
    }

    final images = response.data?['images'];
    if (images is! Map) return null;

    return _nonEmptyString(images['common']) ??
        _nonEmptyString(images['large']) ??
        _nonEmptyString(images['medium']);
  }
}

int? _asInt(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

String? _nonEmptyString(Object? raw) {
  if (raw is String && raw.isNotEmpty) return raw;
  return null;
}

@riverpod
BangumiEpisodeCollectionApi bangumiEpisodeCollectionApi(Ref ref) {
  final api = BangumiEpisodeCollectionApi();
  ref.onDispose(api.close);
  return api;
}
