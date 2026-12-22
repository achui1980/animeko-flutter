import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

WatchHistoryEntry _entry({
  required int subjectId,
  String subjectName = '葬送的芙莉莲',
  String? imageUrl = 'https://lain.bgm.tv/pic/cover/l/01.jpg',
  String episodeTitle = '01',
  String sourceId = 'mikan-rss',
  int? bangumiEpisodeId = 1001,
  int positionMs = 120000,
  int durationMs = 1440000,
  int updatedAtMillis = 1700000000000,
}) {
  return WatchHistoryEntry(
    subjectId: subjectId,
    subjectName: subjectName,
    imageUrl: imageUrl,
    episodeTitle: episodeTitle,
    sourceId: sourceId,
    bangumiEpisodeId: bangumiEpisodeId,
    positionMs: positionMs,
    durationMs: durationMs,
    updatedAtMillis: updatedAtMillis,
  );
}

void main() {
  group('WatchHistoryEntry', () {
    test(
      'serializes and deserializes all fields including nullable fields',
      () {
        final full = _entry(
          subjectId: 400602,
          imageUrl: 'https://example.com/cover.jpg',
          bangumiEpisodeId: 12345,
        );
        final restoredFull = WatchHistoryEntry.fromJson(full.toJson());
        expect(restoredFull, equals(full));

        final withNulls = _entry(
          subjectId: 400602,
          imageUrl: null,
          bangumiEpisodeId: null,
        );
        final restoredNulls = WatchHistoryEntry.fromJson(withNulls.toJson());
        expect(restoredNulls, equals(withNulls));
        expect(restoredNulls.imageUrl, isNull);
        expect(restoredNulls.bangumiEpisodeId, isNull);
      },
    );
  });

  group('WatchHistoryStorage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test(
      'returns empty list when unset or when stored payload is corrupted',
      () async {
        SharedPreferences.setMockInitialValues({
          'watch_history_v1': '{not-a-json-array',
        });
        final prefs = await SharedPreferences.getInstance();
        final storage = WatchHistoryStorage(prefs);

        expect(await storage.getAll(), isEmpty);
      },
    );

    test(
      'upserts newest entries first and deduplicates by subjectId to front',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final storage = WatchHistoryStorage(prefs);

        await storage.upsert(
          _entry(
            subjectId: 1,
            subjectName: 'Show A',
            episodeTitle: '01',
            positionMs: 10000,
            updatedAtMillis: 100,
          ),
        );
        await storage.upsert(
          _entry(
            subjectId: 2,
            subjectName: 'Show B',
            episodeTitle: '03',
            positionMs: 20000,
            updatedAtMillis: 200,
          ),
        );
        await storage.upsert(
          _entry(
            subjectId: 1,
            subjectName: 'Show A',
            episodeTitle: '02',
            positionMs: 45000,
            updatedAtMillis: 300,
          ),
        );

        final history = await storage.getAll();
        expect(history, hasLength(2));
        expect(history[0].subjectId, 1);
        expect(history[0].episodeTitle, '02');
        expect(history[0].positionMs, 45000);
        expect(history[1].subjectId, 2);
        expect(history[1].episodeTitle, '03');
      },
    );

    test('caps stored history at 100 most recent entries', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = WatchHistoryStorage(prefs);

      for (var i = 1; i <= 105; i++) {
        await storage.upsert(
          _entry(
            subjectId: i,
            subjectName: 'Show $i',
            updatedAtMillis: i * 1000,
          ),
        );
      }

      final history = await storage.getAll();
      expect(history, hasLength(100));
      expect(history.first.subjectId, 105);
      expect(history.last.subjectId, 6);
    });

    test('removes a single subjectId and clears all history', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = WatchHistoryStorage(prefs);

      await storage.upsert(_entry(subjectId: 10));
      await storage.upsert(_entry(subjectId: 20));
      await storage.upsert(_entry(subjectId: 30));

      await storage.remove(20);
      expect((await storage.getAll()).map((e) => e.subjectId).toList(), [
        30,
        10,
      ]);

      await storage.clear();
      expect(await storage.getAll(), isEmpty);
    });

    test(
      'watchHistoryStorageProvider resolves storage backed by SharedPreferences',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final storage = await container.read(
          watchHistoryStorageProvider.future,
        );
        await storage.upsert(_entry(subjectId: 99, episodeTitle: '12'));

        final reloaded = await storage.getAll();
        expect(reloaded, hasLength(1));
        expect(reloaded.single.subjectId, 99);
        expect(reloaded.single.episodeTitle, '12');
      },
    );

    test(
      'upsert preserves existing non-empty imageUrl when incoming entry omits imageUrl',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final storage = WatchHistoryStorage(prefs);

        await storage.upsert(
          _entry(
            subjectId: 77,
            imageUrl: 'https://lain.bgm.tv/pic/cover/c/77.jpg',
            episodeTitle: '01',
            positionMs: 1000,
          ),
        );
        await storage.upsert(
          _entry(
            subjectId: 77,
            imageUrl: null,
            episodeTitle: '02',
            positionMs: 5000,
          ),
        );

        final history = await storage.getAll();
        expect(history, hasLength(1));
        expect(history.single.episodeTitle, '02');
        expect(
          history.single.imageUrl,
          'https://lain.bgm.tv/pic/cover/c/77.jpg',
        );
      },
    );

    test(
      'updateImageUrl updates cover in place without reordering or mutating progress',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final storage = WatchHistoryStorage(prefs);

        await storage.upsert(
          _entry(
            subjectId: 1,
            imageUrl: null,
            positionMs: 3333,
            updatedAtMillis: 100,
          ),
        );
        await storage.upsert(
          _entry(
            subjectId: 2,
            imageUrl: 'https://lain.bgm.tv/pic/cover/c/02.jpg',
            positionMs: 4444,
            updatedAtMillis: 200,
          ),
        );

        final updated = await storage.updateImageUrl(
          1,
          'https://lain.bgm.tv/pic/cover/c/01.jpg',
        );
        expect(updated, isTrue);

        final history = await storage.getAll();
        expect(history.map((e) => e.subjectId).toList(), [2, 1]);
        expect(history[1].imageUrl, 'https://lain.bgm.tv/pic/cover/c/01.jpg');
        expect(history[1].positionMs, 3333);
        expect(history[1].updatedAtMillis, 100);
      },
    );
  });
}
