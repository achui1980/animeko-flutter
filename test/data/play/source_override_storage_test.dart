import 'package:animeko_flutter/data/play/source_override_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SourceOverrideStorage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    Future<SourceOverrideStorage> createStorage() async {
      final prefs = await SharedPreferences.getInstance();
      return SourceOverrideStorage(prefs);
    }

    group('manual bindings', () {
      test('getBinding returns null when nothing is stored', () async {
        final storage = await createStorage();
        expect(storage.getBinding(42, 'anime1'), isNull);
      });

      test('setBinding then getBinding round-trips all fields', () async {
        final storage = await createStorage();
        const binding = SourceManualBinding(
          sourceId: 'anime1',
          candidateId: '1024',
          candidateTitle: '葬送的芙莉蓮 [1-28]',
          customQuery: '芙莉蓮',
        );

        await storage.setBinding(42, binding);

        final loaded = storage.getBinding(42, 'anime1');
        expect(loaded, equals(binding));
        expect(loaded?.sourceId, 'anime1');
        expect(loaded?.candidateId, '1024');
        expect(loaded?.candidateTitle, '葬送的芙莉蓮 [1-28]');
        expect(loaded?.customQuery, '芙莉蓮');
      });

      test(
        'isolates bindings across different subjects and sourceIds',
        () async {
          final storage = await createStorage();
          const b1 = SourceManualBinding(
            sourceId: 'anime1',
            candidateId: '1',
            candidateTitle: 'Title 1',
            customQuery: 'q1',
          );
          const b2 = SourceManualBinding(
            sourceId: 'agedm',
            candidateId: '2',
            candidateTitle: 'Title 2',
            customQuery: 'q2',
          );
          const bOtherSubject = SourceManualBinding(
            sourceId: 'anime1',
            candidateId: '3',
            candidateTitle: 'Title 3',
            customQuery: 'q3',
          );

          await storage.setBinding(1, b1);
          await storage.setBinding(1, b2);
          await storage.setBinding(10, bOtherSubject);

          expect(storage.getBinding(1, 'anime1'), equals(b1));
          expect(storage.getBinding(1, 'agedm'), equals(b2));
          expect(storage.getBinding(10, 'anime1'), equals(bOtherSubject));
        },
      );

      test('clearBinding removes only the targeted source binding', () async {
        final storage = await createStorage();
        const b1 = SourceManualBinding(
          sourceId: 'anime1',
          candidateId: '1',
          candidateTitle: 'Title 1',
          customQuery: 'q1',
        );
        const b2 = SourceManualBinding(
          sourceId: 'agedm',
          candidateId: '2',
          candidateTitle: 'Title 2',
          customQuery: 'q2',
        );

        await storage.setBinding(42, b1);
        await storage.setBinding(42, b2);
        await storage.clearBinding(42, 'anime1');

        expect(storage.getBinding(42, 'anime1'), isNull);
        expect(storage.getBinding(42, 'agedm'), equals(b2));
      });

      test('handles corrupted JSON gracefully by returning null', () async {
        SharedPreferences.setMockInitialValues({
          'source_binding:42:anime1': '{not-valid-json',
        });
        final storage = await createStorage();
        expect(storage.getBinding(42, 'anime1'), isNull);
      });
    });

    group('episode offsets', () {
      test('getEpisodeOffset defaults to 0 when unset', () async {
        final storage = await createStorage();
        expect(storage.getEpisodeOffset(42, 'anime1'), 0);
        expect(storage.getAllOffsets(42), isEmpty);
      });

      test('setEpisodeOffset supports positive and negative offsets', () async {
        final storage = await createStorage();
        await storage.setEpisodeOffset(42, 'anime1', 1);
        await storage.setEpisodeOffset(42, 'omofun', -2);

        expect(storage.getEpisodeOffset(42, 'anime1'), 1);
        expect(storage.getEpisodeOffset(42, 'omofun'), -2);
        expect(storage.getAllOffsets(42), {'anime1': 1, 'omofun': -2});
      });

      test(
        'setting offset back to 0 resets offset and cleans getAllOffsets',
        () async {
          final storage = await createStorage();
          await storage.setEpisodeOffset(42, 'anime1', 3);
          await storage.setEpisodeOffset(42, 'anime1', 0);

          expect(storage.getEpisodeOffset(42, 'anime1'), 0);
          expect(storage.getAllOffsets(42), isEmpty);
        },
      );

      test(
        'getAllOffsets does not collide between subjectId 1 and 10 or sourceIds with colons',
        () async {
          final storage = await createStorage();
          await storage.setEpisodeOffset(1, 'rss:mikan', 1);
          await storage.setEpisodeOffset(10, 'anime1', -1);

          expect(storage.getAllOffsets(1), {'rss:mikan': 1});
          expect(storage.getAllOffsets(10), {'anime1': -1});
        },
      );
    });

    test('sourceOverrideStorageProvider resolves via Riverpod', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final storage = await container.read(
        sourceOverrideStorageProvider.future,
      );
      await storage.setEpisodeOffset(99, 'xifan', 2);
      expect(storage.getEpisodeOffset(99, 'xifan'), 2);
    });
  });
}
