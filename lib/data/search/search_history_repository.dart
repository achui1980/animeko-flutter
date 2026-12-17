import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../local_database.dart';

part 'search_history_repository.g.dart';

/// Maximum number of recent search queries retained locally.
const maxSearchHistoryEntries = 20;

/// Plain-Dart representation of a row in the `searchHistory` table.
class SearchHistoryEntry {
  const SearchHistoryEntry({
    required this.id,
    required this.query,
    required this.searchedAt,
  });

  factory SearchHistoryEntry.fromRow(SearchHistoryData row) =>
      SearchHistoryEntry(
        id: row.id,
        query: row.query,
        searchedAt: row.searchedAt,
      );

  final int id;
  final String query;
  final DateTime searchedAt;
}

/// Local persistence for recent search queries backed by [AppDatabase]'s
/// existing `searchHistory` table.
class SearchHistoryRepository {
  SearchHistoryRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  SimpleSelectStatement<$SearchHistoryTable, SearchHistoryData> _recentSelect(
    int limit,
  ) {
    return _db.select(_db.searchHistory)
      ..orderBy([
        (t) => OrderingTerm.desc(t.searchedAt),
        (t) => OrderingTerm.desc(t.id),
      ])
      ..limit(limit);
  }

  /// Streams the most recent search history entries ordered newest-first.
  Stream<List<SearchHistoryEntry>> watchRecent({
    int limit = maxSearchHistoryEntries,
  }) {
    return _recentSelect(
      limit,
    ).watch().map((rows) => rows.map(SearchHistoryEntry.fromRow).toList());
  }

  /// Fetches the most recent search history entries ordered newest-first.
  Future<List<SearchHistoryEntry>> getRecent({
    int limit = maxSearchHistoryEntries,
  }) async {
    final rows = await _recentSelect(limit).get();
    return rows.map(SearchHistoryEntry.fromRow).toList();
  }

  /// Records [query] (trimmed), deduplicating any existing matching entry and
  /// pruning older rows beyond [maxSearchHistoryEntries].
  Future<void> record(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    await _db.transaction(() async {
      await (_db.delete(
        _db.searchHistory,
      )..where((t) => t.query.equals(trimmed))).go();

      await _db
          .into(_db.searchHistory)
          .insert(
            SearchHistoryCompanion.insert(query: trimmed, searchedAt: _clock()),
          );

      final allRows =
          await (_db.select(_db.searchHistory)..orderBy([
                (t) => OrderingTerm.desc(t.searchedAt),
                (t) => OrderingTerm.desc(t.id),
              ]))
              .get();

      if (allRows.length > maxSearchHistoryEntries) {
        final staleIds = allRows
            .skip(maxSearchHistoryEntries)
            .map((row) => row.id)
            .toList();
        await (_db.delete(
          _db.searchHistory,
        )..where((t) => t.id.isIn(staleIds))).go();
      }
    });
  }

  /// Deletes a single search history entry by its primary key [id].
  Future<void> deleteById(int id) async {
    await (_db.delete(_db.searchHistory)..where((t) => t.id.equals(id))).go();
  }

  /// Deletes any search history entry matching [query] (trimmed).
  Future<void> deleteQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    await (_db.delete(
      _db.searchHistory,
    )..where((t) => t.query.equals(trimmed))).go();
  }

  /// Clears all local search history entries.
  Future<void> clearAll() async {
    await _db.delete(_db.searchHistory).go();
  }
}

@riverpod
SearchHistoryRepository searchHistoryRepository(Ref ref) =>
    SearchHistoryRepository(ref.watch(appDatabaseProvider));
