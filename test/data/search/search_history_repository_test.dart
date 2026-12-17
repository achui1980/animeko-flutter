import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/search/search_history_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late DateTime currentTime;
  late SearchHistoryRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    currentTime = DateTime.utc(2026, 5, 1, 12, 0, 0);
    repository = SearchHistoryRepository(
      db,
      clock: () {
        final now = currentTime;
        currentTime = currentTime.add(const Duration(seconds: 1));
        return now;
      },
    );
  });

  tearDown(() => db.close());

  test('getRecent returns empty list initially', () async {
    expect(await repository.getRecent(), isEmpty);
  });

  test(
    'record trims query, ignores blank strings, and orders newest first',
    () async {
      await repository.record('   ');
      await repository.record('');
      await repository.record('  葬送的芙莉莲  ');
      await repository.record('迷宫饭');

      final recent = await repository.getRecent();
      expect(recent.map((e) => e.query).toList(), ['迷宫饭', '葬送的芙莉莲']);
    },
  );

  test(
    'record deduplicates matching query and refreshes its timestamp to newest',
    () async {
      await repository.record('芙莉莲');
      await repository.record('迷宫饭');
      await repository.record('药屋少女的呢喃');
      await repository.record('  芙莉莲 ');

      final recent = await repository.getRecent();
      expect(recent.map((e) => e.query).toList(), ['芙莉莲', '药屋少女的呢喃', '迷宫饭']);
    },
  );

  test('record retains at most 20 most recent entries', () async {
    for (var i = 1; i <= 25; i++) {
      await repository.record('query_$i');
    }

    final recent = await repository.getRecent(limit: 50);
    expect(recent, hasLength(20));
    expect(recent.first.query, 'query_25');
    expect(recent.last.query, 'query_6');
  });

  test('deleteById, deleteQuery, and clearAll remove entries', () async {
    await repository.record('A');
    await repository.record('B');
    await repository.record('C');

    final initial = await repository.getRecent();
    final bEntry = initial.firstWhere((e) => e.query == 'B');

    await repository.deleteById(bEntry.id);
    expect((await repository.getRecent()).map((e) => e.query).toList(), [
      'C',
      'A',
    ]);

    await repository.deleteQuery('C');
    expect((await repository.getRecent()).map((e) => e.query).toList(), ['A']);

    await repository.clearAll();
    expect(await repository.getRecent(), isEmpty);
  });

  test('watchRecent emits updates as entries change', () async {
    final emissions = <List<String>>[];
    final sub = repository.watchRecent().listen(
      (rows) => emissions.add(rows.map((e) => e.query).toList()),
    );
    addTearDown(sub.cancel);

    await pumpEventQueue();
    await repository.record('孤独摇滚');
    await pumpEventQueue();
    await repository.clearAll();
    await pumpEventQueue();

    expect(emissions, <List<String>>[
      [],
      ['孤独摇滚'],
      [],
    ]);
  });

  test('searchHistoryRepositoryProvider wires AppDatabase', () async {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);

    final repo = container.read(searchHistoryRepositoryProvider);
    await repo.record('败犬女主太多了');

    final rows = await repo.getRecent();
    expect(rows.single.query, '败犬女主太多了');
  });
}
