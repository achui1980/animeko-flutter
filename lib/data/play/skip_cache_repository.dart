// lib/data/play/skip_cache_repository.dart
import 'dart:convert';

import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'skip_cache_repository.g.dart';

class MalLookupCacheEntry {
  const MalLookupCacheEntry({required this.malId});

  final int? malId;
}

class SkipCacheRepository {
  SkipCacheRepository(this._db, {DateTime Function() now = DateTime.now})
    : _now = now;

  static const Duration negativeMalTtl = Duration(days: 7);
  static const Duration positiveSkipTtl = Duration(days: 30);
  static const Duration emptySkipTtl = Duration(days: 3);

  final AppDatabase _db;
  final DateTime Function() _now;

  Future<MalLookupCacheEntry?> readMalId(int subjectId) async {
    final row = await (_db.select(
      _db.malSubjectMappings,
    )..where((t) => t.subjectId.equals(subjectId))).getSingleOrNull();
    if (row == null) return null;
    if (row.malId == null &&
        _now().difference(row.resolvedAt) > negativeMalTtl) {
      return null;
    }
    return MalLookupCacheEntry(malId: row.malId);
  }

  Future<void> saveMalId(int subjectId, int? malId) async {
    await _db
        .into(_db.malSubjectMappings)
        .insertOnConflictUpdate(
          MalSubjectMappingsCompanion.insert(
            subjectId: Value(subjectId),
            malId: Value(malId),
            resolvedAt: _now(),
          ),
        );
  }

  Future<List<CloudSkipInterval>?> readSkipIntervals(
    int malId,
    String episodeNumber,
  ) async {
    final row =
        await (_db.select(_db.episodeSkipCache)..where(
              (t) =>
                  t.malId.equals(malId) & t.episodeNumber.equals(episodeNumber),
            ))
            .getSingleOrNull();
    if (row == null) return null;

    List<CloudSkipInterval> intervals;
    try {
      final decoded = jsonDecode(row.payloadJson);
      if (decoded is! List) return null;
      intervals = decoded
          .whereType<Map>()
          .map(
            (item) =>
                CloudSkipInterval.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList();
    } catch (_) {
      return null;
    }

    final ttl = intervals.isEmpty ? emptySkipTtl : positiveSkipTtl;
    if (_now().difference(row.fetchedAt) > ttl) {
      return null;
    }
    return intervals;
  }

  Future<void> saveSkipIntervals(
    int malId,
    String episodeNumber,
    List<CloudSkipInterval> intervals,
  ) async {
    final encoded = jsonEncode(intervals.map((e) => e.toJson()).toList());
    await _db
        .into(_db.episodeSkipCache)
        .insertOnConflictUpdate(
          EpisodeSkipCacheCompanion.insert(
            malId: malId,
            episodeNumber: episodeNumber,
            payloadJson: encoded,
            fetchedAt: _now(),
          ),
        );
  }
}

@riverpod
SkipCacheRepository skipCacheRepository(Ref ref) {
  return SkipCacheRepository(ref.watch(appDatabaseProvider));
}
