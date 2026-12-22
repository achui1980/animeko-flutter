// lib/data/schedule/season_models.dart

/// Quarterly anime broadcast season.
enum AnimeSeason {
  winter,
  spring,
  summer,
  autumn;

  /// Parses wire value `'WINTER'` / `'SPRING'` / `'SUMMER'` / `'AUTUMN'`
  /// case-insensitively.
  static AnimeSeason fromWire(String raw) {
    switch (raw.trim().toUpperCase()) {
      case 'WINTER':
        return AnimeSeason.winter;
      case 'SPRING':
        return AnimeSeason.spring;
      case 'SUMMER':
        return AnimeSeason.summer;
      case 'AUTUMN':
      case 'FALL':
        return AnimeSeason.autumn;
      default:
        throw ArgumentError.value(raw, 'raw', 'Unknown AnimeSeason wire value');
    }
  }

  /// Resolves the season corresponding to a 1-based calendar [month] (1..12).
  static AnimeSeason fromMonth(int month) {
    if (month <= 3) return AnimeSeason.winter;
    if (month <= 6) return AnimeSeason.spring;
    if (month <= 9) return AnimeSeason.summer;
    return AnimeSeason.autumn;
  }

  /// 1-based quarter number (`1..4`).
  int get quarter {
    switch (this) {
      case AnimeSeason.winter:
        return 1;
      case AnimeSeason.spring:
        return 2;
      case AnimeSeason.summer:
        return 3;
      case AnimeSeason.autumn:
        return 4;
    }
  }

  /// Localized Chinese season label.
  String get label {
    switch (this) {
      case AnimeSeason.winter:
        return '1月冬番';
      case AnimeSeason.spring:
        return '4月春番';
      case AnimeSeason.summer:
        return '7月夏番';
      case AnimeSeason.autumn:
        return '10月秋番';
    }
  }

  /// Short month label (`'1月'`, `'4月'`, `'7月'`, `'10月'`).
  String get shortMonthLabel {
    switch (this) {
      case AnimeSeason.winter:
        return '1月';
      case AnimeSeason.spring:
        return '4月';
      case AnimeSeason.summer:
        return '7月';
      case AnimeSeason.autumn:
        return '10月';
    }
  }

  /// Date bounds used by `/v2/subjects/search` `airDates` filter for [year].
  List<String> airDatesForYear(int year) {
    switch (this) {
      case AnimeSeason.winter:
        return ['>=$year-01-01', '<$year-04-01'];
      case AnimeSeason.spring:
        return ['>=$year-04-01', '<$year-07-01'];
      case AnimeSeason.summer:
        return ['>=$year-07-01', '<$year-10-01'];
      case AnimeSeason.autumn:
        return ['>=$year-10-01', '<${year + 1}-01-01'];
    }
  }
}

/// Metadata for a single anime season returned by `GET /v1/schedule/seasons`.
class SeasonInfo {
  const SeasonInfo({
    required this.year,
    required this.season,
    required this.id,
  });

  factory SeasonInfo.fromJson(Map<String, dynamic> json) {
    final year = json['year'] as int;
    final season = AnimeSeason.fromWire(json['season'] as String);
    final id = (json['id'] as String?) ?? '${year}q${season.quarter}';
    return SeasonInfo(year: year, season: season, id: id);
  }

  factory SeasonInfo.forYearSeason(int year, AnimeSeason season) {
    return SeasonInfo(
      year: year,
      season: season,
      id: '${year}q${season.quarter}',
    );
  }

  final int year;
  final AnimeSeason season;
  final String id;

  String get displayLabel => '$year年 · ${season.label}';

  String get shortLabel => '$year年${season.shortMonthLabel}';

  List<String> get airDatesFilter => season.airDatesForYear(year);

  /// Sorts newer seasons before older ones.
  static int compareNewestFirst(SeasonInfo a, SeasonInfo b) {
    final yearCmp = b.year.compareTo(a.year);
    if (yearCmp != 0) return yearCmp;
    return b.season.quarter.compareTo(a.season.quarter);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeasonInfo &&
          runtimeType == other.runtimeType &&
          year == other.year &&
          season == other.season &&
          id == other.id;

  @override
  int get hashCode => Object.hash(year, season, id);
}

/// Entry returned by `GET /v1/schedule/season/{seasonId}`.
class SeasonAnimeEntry {
  const SeasonAnimeEntry({
    this.bangumiId,
    required this.name,
    this.aliases = const [],
    this.begin,
    this.mikanId,
  });

  factory SeasonAnimeEntry.fromJson(Map<String, dynamic> json) {
    final rawAliases = json['aliases'] as List<dynamic>?;
    final rawBegin = json['begin'] as String?;
    return SeasonAnimeEntry(
      bangumiId: json['bangumiId'] as int?,
      name: (json['name'] as String?) ?? '',
      aliases: rawAliases == null
          ? const []
          : rawAliases.whereType<String>().toList(growable: false),
      begin: rawBegin == null ? null : DateTime.tryParse(rawBegin),
      mikanId: json['mikanId'] as int?,
    );
  }

  final int? bangumiId;
  final String name;
  final List<String> aliases;
  final DateTime? begin;
  final int? mikanId;
}
