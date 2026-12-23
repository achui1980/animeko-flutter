// test/data/play/skip_cache_repository_test.dart
import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/play/skip_cache_repository.dart';
import 'package:animeko_flutter/domain/play/skip_segment.dart';
import 'package:drift/drift.dart' show Migrator;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'positive MAL mapping never expires while negative mapping expires after 7 days',
    () async {
      var now = DateTime.utc(2026, 12, 23);
      final repo = SkipCacheRepository(db, now: () => now);

      expect(await repo.readMalId(400602), isNull);

      await repo.saveMalId(400602, 52991);
      await repo.saveMalId(999999, null);

      expect((await repo.readMalId(400602))?.malId, 52991);
      final negFresh = await repo.readMalId(999999);
      expect(negFresh, isNotNull);
      expect(negFresh!.malId, isNull);

      // Advance 8 days -> negative expires, positive remains valid.
      now = now.add(const Duration(days: 8));
      expect((await repo.readMalId(400602))?.malId, 52991);
      expect(await repo.readMalId(999999), isNull);

      // Advance 400 days -> positive still valid.
      now = now.add(const Duration(days: 400));
      expect((await repo.readMalId(400602))?.malId, 52991);
    },
  );

  test(
    'non-empty skip intervals expire after 30d and empty intervals after 3d',
    () async {
      var now = DateTime.utc(2026, 12, 23);
      final repo = SkipCacheRepository(db, now: () => now);

      const sample = [
        CloudSkipInterval(
          id: 'op-1',
          kind: SkipSegmentKind.opening,
          start: Duration(seconds: 40),
          end: Duration(seconds: 130),
          episodeLengthSec: 1420,
        ),
      ];

      await repo.saveSkipIntervals(52991, '1', sample);
      await repo.saveSkipIntervals(52991, '2', const []);

      expect(await repo.readSkipIntervals(52991, '1'), hasLength(1));
      expect(await repo.readSkipIntervals(52991, '2'), isEmpty);

      // After 4 days: empty entry ('2') expires -> null, non-empty ('1') remains.
      now = now.add(const Duration(days: 4));
      expect(await repo.readSkipIntervals(52991, '1'), hasLength(1));
      expect(await repo.readSkipIntervals(52991, '2'), isNull);

      // After 31 total days: non-empty ('1') also expires -> null.
      now = now.add(const Duration(days: 27));
      expect(await repo.readSkipIntervals(52991, '1'), isNull);
    },
  );

  test(
    'onUpgrade from schema 5 creates malSubjectMappings and episodeSkipCache tables',
    () async {
      await db.customStatement('DROP TABLE mal_subject_mappings');
      await db.customStatement('DROP TABLE episode_skip_cache');

      await db.migration.onUpgrade(Migrator(db), 5, 6);

      final now = DateTime.utc(2026, 12, 23);
      final repo = SkipCacheRepository(db, now: () => now);

      await repo.saveMalId(400602, 52991);
      await repo.saveSkipIntervals(52991, '1.5', const [
        CloudSkipInterval(
          id: 'ed-1',
          kind: SkipSegmentKind.ending,
          start: Duration(seconds: 1300),
          end: Duration(seconds: 1390),
          episodeLengthSec: 1420,
        ),
      ]);

      expect((await repo.readMalId(400602))?.malId, 52991);
      final intervals = await repo.readSkipIntervals(52991, '1.5');
      expect(intervals, hasLength(1));
      expect(intervals!.single.id, 'ed-1');
      expect(intervals.single.kind, SkipSegmentKind.ending);
      expect(intervals.single.start, const Duration(seconds: 1300));
      expect(intervals.single.end, const Duration(seconds: 1390));
      expect(intervals.single.episodeLengthSec, 1420);
    },
  );

  test('upserts overwrite existing MAL and skip interval entries', () async {
    var now = DateTime.utc(2026, 12, 23);
    final repo = SkipCacheRepository(db, now: () => now);

    await repo.saveMalId(400602, null);
    await repo.saveSkipIntervals(52991, '1', const []);

    now = now.add(const Duration(days: 5));
    await repo.saveMalId(400602, 52991);
    await repo.saveSkipIntervals(52991, '1', const [
      CloudSkipInterval(
        id: 'op-2',
        kind: SkipSegmentKind.opening,
        start: Duration(seconds: 10),
        end: Duration(seconds: 100),
        episodeLengthSec: 1440,
      ),
    ]);

    expect((await repo.readMalId(400602))?.malId, 52991);
    final intervals = await repo.readSkipIntervals(52991, '1');
    expect(intervals, hasLength(1));
    expect(intervals!.single.id, 'op-2');
  });

  test('corrupted payloadJson in episodeSkipCache returns null safely', () async {
    final now = DateTime.utc(2026, 12, 23);
    final repo = SkipCacheRepository(db, now: () => now);

    await db.customStatement(
      'INSERT INTO episode_skip_cache (mal_id, episode_number, payload_json, fetched_at) '
      "VALUES (52991, 'bad', '{not-a-json-list', ?)",
      [now.millisecondsSinceEpoch ~/ 1000],
    );

    expect(await repo.readSkipIntervals(52991, 'bad'), isNull);
  });

  test(
    'skipCacheRepositoryProvider wires against appDatabaseProvider',
    () async {
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      final repo = container.read(skipCacheRepositoryProvider);
      await repo.saveMalId(400602, 52991);
      expect((await repo.readMalId(400602))?.malId, 52991);
    },
  );
}
