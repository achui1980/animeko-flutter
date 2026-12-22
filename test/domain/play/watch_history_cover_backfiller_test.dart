import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/domain/play/watch_history_cover_backfiller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'backfillWatchHistoryCovers skips entries with covers, respects attemptedSubjectIds, and bounds concurrency',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = WatchHistoryStorage(
        await SharedPreferences.getInstance(),
      );
      await storage.upsert(
        const WatchHistoryEntry(
          subjectId: 1,
          subjectName: 'Already Covered',
          imageUrl: 'https://lain.bgm.tv/pic/cover/c/01.jpg',
          episodeTitle: '01',
          sourceId: 'anime1',
          positionMs: 1000,
          durationMs: 2000,
          updatedAtMillis: 10,
        ),
      );
      for (var id = 2; id <= 6; id++) {
        await storage.upsert(
          WatchHistoryEntry(
            subjectId: id,
            subjectName: 'Show $id',
            episodeTitle: '01',
            sourceId: 'anime1',
            positionMs: 1000,
            durationMs: 2000,
            updatedAtMillis: 10 + id,
          ),
        );
      }

      var active = 0;
      var maxObservedConcurrency = 0;
      final fetched = <int>[];
      final attempted = <int>{};
      final entries = await storage.getAll();

      final updated = await backfillWatchHistoryCovers(
        storage: storage,
        entries: entries,
        fetchRemoteCover: (subjectId) async {
          fetched.add(subjectId);
          active++;
          if (active > maxObservedConcurrency) {
            maxObservedConcurrency = active;
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
          active--;
          return subjectId == 5
              ? null
              : 'https://lain.bgm.tv/pic/cover/c/0$subjectId.jpg';
        },
        isAlive: () => true,
        attemptedSubjectIds: attempted,
        maxConcurrency: 2,
      );

      expect(updated, isTrue);
      expect(maxObservedConcurrency, lessThanOrEqualTo(2));
      expect(fetched, isNot(contains(1)));

      final healed = await storage.getAll();
      final byId = {for (final e in healed) e.subjectId: e.imageUrl};
      expect(byId[1], 'https://lain.bgm.tv/pic/cover/c/01.jpg');
      expect(byId[2], 'https://lain.bgm.tv/pic/cover/c/02.jpg');
      expect(byId[5], isNull);

      // Second pass with same attemptedSubjectIds does not re-hit remote API.
      fetched.clear();
      final secondPass = await backfillWatchHistoryCovers(
        storage: storage,
        entries: healed,
        fetchRemoteCover: (_) async {
          fetched.add(999);
          return null;
        },
        isAlive: () => true,
        attemptedSubjectIds: attempted,
      );
      expect(secondPass, isFalse);
      expect(fetched, isEmpty);
    },
  );
}
