// lib/data/search/search_api.dart
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../api_client.dart';
import 'search_models.dart';
import 'search_sort_by.dart';

part 'search_api.g.dart';

/// GET /v2/subjects/search -- keyword, tags, airDates, ranks, ratings, and sort.
class SearchApi {
  SearchApi(this._dio);
  final Dio _dio;

  Future<SearchResponse> search({
    String keywords = '',
    List<String>? tags,
    List<String>? airDates,
    List<String>? ranks,
    List<String>? ratings,
    SearchSortBy? sortBy,
    int offset = 0,
    int limit = 20,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v2/subjects/search',
      queryParameters: {
        'q': keywords,
        if (tags != null && tags.isNotEmpty) 'tags': tags.join(','),
        if (airDates != null && airDates.isNotEmpty)
          'airDates': airDates.join(','),
        if (ranks != null && ranks.isNotEmpty) 'ranks': ranks.join(','),
        if (ratings != null && ratings.isNotEmpty) 'ratings': ratings.join(','),
        if (sortBy != null) 'sortBy': sortBy.wireValue,
        'offset': offset,
        'limit': limit,
      },
    );
    return SearchResponse.fromJson(response.data!);
  }
}

@riverpod
SearchApi searchApi(Ref ref) => SearchApi(ref.watch(dioProvider));
