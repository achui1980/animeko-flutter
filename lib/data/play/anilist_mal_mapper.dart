// lib/data/play/anilist_mal_mapper.dart
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'anilist_mal_mapper.g.dart';

const String _aniListGraphQlQuery = r'''
query ($search: String) {
  Page(perPage: 8) {
    media(search: $search, type: ANIME) {
      idMal
      format
      episodes
      startDate { year month day }
      title { native romaji english }
      synonyms
    }
  }
}
''';

class AniListMalMapper {
  AniListMalMapper({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://graphql.anilist.co',
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
            ),
          );

  static const int acceptanceScore = 65;

  final Dio _dio;

  Future<int?> resolveMalId(SubjectDetail subject) async {
    final searchTerms = <String>[
      if (subject.name.trim().isNotEmpty) subject.name.trim(),
      ...subject.aliases.map((a) => a.trim()).where((a) => a.isNotEmpty),
      if (subject.nameCn.trim().isNotEmpty) subject.nameCn.trim(),
    ];

    final tried = <String>{};
    for (final term in searchTerms) {
      if (!tried.add(term)) continue;
      final candidates = await _queryCandidates(term);
      final bestMalId = _pickBestCandidate(subject, candidates);
      if (bestMalId != null) return bestMalId;
      if (tried.length >= 2) break;
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _queryCandidates(String search) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '',
      data: <String, dynamic>{
        'query': _aniListGraphQlQuery,
        'variables': <String, dynamic>{'search': search},
      },
    );
    final media = response.data?['data']?['Page']?['media'];
    if (media is! List) {
      if (response.data?['errors'] != null) {
        throw StateError('AniList GraphQL returned errors');
      }
      return const [];
    }
    return media
        .whereType<Map>()
        .map((entry) => Map<String, dynamic>.from(entry))
        .toList();
  }

  int? _pickBestCandidate(
    SubjectDetail subject,
    List<Map<String, dynamic>> candidates,
  ) {
    final subjectAirDate = _parseAirDate(subject.airDate);
    final subjectTitles = <String>{
      _normalizeTitle(subject.name),
      _normalizeTitle(subject.nameCn),
      ...subject.aliases.map(_normalizeTitle),
    }..removeWhere((t) => t.isEmpty);

    int bestScore = -1;
    int? bestMalId;

    for (final candidate in candidates) {
      final malId = (candidate['idMal'] as num?)?.toInt();
      if (malId == null || malId <= 0) continue;

      final format = (candidate['format'] as String?)?.toUpperCase();
      if (_isHardFormatMismatch(subject.platform, format)) continue;

      final startMap = candidate['startDate'] is Map
          ? Map<String, dynamic>.from(candidate['startDate'] as Map)
          : const <String, dynamic>{};
      final cYear = (startMap['year'] as num?)?.toInt();
      final cMonth = (startMap['month'] as num?)?.toInt();
      final cDay = (startMap['day'] as num?)?.toInt();

      var dateScore = 0;
      if (subjectAirDate != null && cYear != null) {
        if (cMonth != null && cDay != null) {
          final cDate = DateTime.utc(cYear, cMonth, cDay);
          final diffDays = subjectAirDate.difference(cDate).inDays.abs();
          if (diffDays > 60) continue;
          if (diffDays <= 7) {
            dateScore = 35;
          } else if (diffDays <= 45) {
            dateScore = 25;
          } else if (subjectAirDate.year == cYear &&
              subjectAirDate.month == cMonth) {
            dateScore = 20;
          }
        } else {
          if ((subjectAirDate.year - cYear).abs() > 1) continue;
          if (subjectAirDate.year == cYear &&
              cMonth != null &&
              subjectAirDate.month == cMonth) {
            dateScore = 20;
          }
        }
      }

      final titleScore = _scoreTitles(subjectTitles, candidate);
      final formatScore = _matchesFormat(subject.platform, format) ? 10 : 0;
      final candidateEpisodes = (candidate['episodes'] as num?)?.toInt();
      final subjectEpisodeCount =
          subject.episodeCount ??
          int.tryParse(subject.infoboxValue('话数')?.trim() ?? '');
      final episodeScore =
          (subjectEpisodeCount != null &&
              subjectEpisodeCount > 0 &&
              candidateEpisodes == subjectEpisodeCount)
          ? 5
          : 0;

      final total = titleScore + dateScore + formatScore + episodeScore;
      if (total > bestScore) {
        bestScore = total;
        bestMalId = malId;
      }
    }

    return bestScore >= acceptanceScore ? bestMalId : null;
  }

  int _scoreTitles(Set<String> subjectTitles, Map<String, dynamic> candidate) {
    if (subjectTitles.isEmpty) return 0;
    final titleMap = candidate['title'] is Map
        ? Map<String, dynamic>.from(candidate['title'] as Map)
        : const <String, dynamic>{};
    final synonyms = candidate['synonyms'] is List
        ? (candidate['synonyms'] as List).whereType<String>()
        : const <String>[];

    final candidateTitles = <String>{
      _normalizeTitle(titleMap['native'] as String? ?? ''),
      _normalizeTitle(titleMap['romaji'] as String? ?? ''),
      _normalizeTitle(titleMap['english'] as String? ?? ''),
      ...synonyms.map(_normalizeTitle),
    }..removeWhere((t) => t.isEmpty);

    for (final sTitle in subjectTitles) {
      if (candidateTitles.contains(sTitle)) return 50;
    }

    for (final sTitle in subjectTitles) {
      for (final cTitle in candidateTitles) {
        final shorter = sTitle.length <= cTitle.length ? sTitle : cTitle;
        final longer = sTitle.length <= cTitle.length ? cTitle : sTitle;
        if (shorter.length >= 4 &&
            longer.contains(shorter) &&
            shorter.length / longer.length >= 0.8) {
          return 30;
        }
      }
    }
    return 0;
  }

  bool _isHardFormatMismatch(String? bangumiPlatform, String? aniListFormat) {
    if (bangumiPlatform == null || aniListFormat == null) return false;
    final isBangumiMovie = bangumiPlatform == '剧场版';
    final isAniListMovie = aniListFormat == 'MOVIE';
    return isBangumiMovie != isAniListMovie;
  }

  bool _matchesFormat(String? bangumiPlatform, String? aniListFormat) {
    if (bangumiPlatform == null || aniListFormat == null) return false;
    return switch (bangumiPlatform) {
      'TV' => aniListFormat == 'TV' || aniListFormat == 'TV_SHORT',
      'OVA' => aniListFormat == 'OVA' || aniListFormat == 'SPECIAL',
      'Web' => aniListFormat == 'ONA',
      '剧场版' => aniListFormat == 'MOVIE',
      _ => false,
    };
  }

  DateTime? _parseAirDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime.utc(y, m, d);
  }

  String _normalizeTitle(String raw) {
    return raw.toLowerCase().replaceAll(
      RegExp(r'[\s\p{P}\p{S}]+', unicode: true),
      '',
    );
  }
}

@riverpod
AniListMalMapper aniListMalMapper(Ref ref) {
  return AniListMalMapper();
}
