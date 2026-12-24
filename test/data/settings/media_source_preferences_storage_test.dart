import 'package:animeko_flutter/data/settings/media_source_preferences_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('normalizes stored ids and preserves opt-in defaults', () async {
    SharedPreferences.setMockInitialValues({
      'media_sources.order': ['mikan', 'unknown', 'anime1', 'mikan'],
      'media_sources.disabled': ['xifan', 'unknown'],
    });
    final storage = MediaSourcePreferencesStorage(
      await SharedPreferences.getInstance(),
    );
    final value = storage.load();
    expect(value.orderedSourceIds, [
      'mikan',
      'anime1',
      'xifan',
      'agedm',
      'omofun',
      'dilidili',
      'yinghua',
    ]);
    expect(value.disabledSourceIds, containsAll(['xifan', 'yinghua']));
    expect(value.disabledSourceIds, isNot(contains('unknown')));
  });

  test('controller persists changes and resets defaults', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sub = container.listen(mediaSourcePreferencesProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(mediaSourcePreferencesProvider.future);
    final controller = container.read(mediaSourcePreferencesProvider.notifier);
    await controller.setSourceEnabled('yinghua', true);
    await controller.reorder(0, 3);
    expect(
      container
          .read(mediaSourcePreferencesProvider)
          .value!
          .orderedSourceIds
          .first,
      'xifan',
    );
    final saved = MediaSourcePreferencesStorage(
      await SharedPreferences.getInstance(),
    ).load();
    expect(saved.disabledSourceIds, isNot(contains('yinghua')));
    expect(saved.orderedSourceIds.first, 'xifan');
    await controller.resetToDefaults();
    expect(
      container
          .read(mediaSourcePreferencesProvider)
          .value!
          .orderedSourceIds
          .first,
      'anime1',
    );
    expect(
      container.read(mediaSourcePreferencesProvider).value!.disabledSourceIds,
      contains('yinghua'),
    );
  });

  test('concurrent changes are both retained and persisted', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final sub = container.listen(mediaSourcePreferencesProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(mediaSourcePreferencesProvider.future);
    final controller = container.read(mediaSourcePreferencesProvider.notifier);
    await Future.wait([
      controller.setSourceEnabled('anime1', false),
      controller.setSourceEnabled('xifan', false),
    ]);
    final saved = MediaSourcePreferencesStorage(
      await SharedPreferences.getInstance(),
    ).load();
    expect(saved.disabledSourceIds, containsAll(['anime1', 'xifan']));
    expect(
      container.read(mediaSourcePreferencesProvider).value!.disabledSourceIds,
      containsAll(['anime1', 'xifan']),
    );
  });

  test(
    'mediaSourceCatalogForOs includes mikan on desktop and hides mikan on mobile',
    () {
      expect(supportsDesktopTorrentSidecar('macos'), isTrue);
      expect(supportsDesktopTorrentSidecar('windows'), isTrue);
      expect(supportsDesktopTorrentSidecar('linux'), isTrue);
      expect(supportsDesktopTorrentSidecar('android'), isFalse);
      expect(supportsDesktopTorrentSidecar('ios'), isFalse);

      expect(
        mediaSourceCatalogForOs('windows').map((d) => d.id),
        contains('mikan'),
      );
      expect(
        mediaSourceCatalogForOs('android').map((d) => d.id),
        isNot(contains('mikan')),
      );
      expect(mediaSourceCatalogForOs('android'), hasLength(6));
    },
  );
}
