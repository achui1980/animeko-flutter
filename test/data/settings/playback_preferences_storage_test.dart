import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('PlaybackPreferencesStorage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('returns expected defaults when preferences are empty', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);

      expect(storage.defaultSpeed, 1.0);
      expect(storage.autoPlayNext, isTrue);
      expect(storage.autoMarkWatched, isTrue);
      expect(storage.preferredResolution, '1080p');
      expect(storage.preferredSubtitleLang, 'any');
      expect(storage.preferredCodec, 'any');
      expect(storage.getPreferredSubgroup(42), isNull);
    });

    test('persists and reads back all scalar preferences', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);

      await storage.setDefaultSpeed(1.5);
      await storage.setAutoPlayNext(false);
      await storage.setAutoMarkWatched(false);
      await storage.setPreferredResolution('2160p');
      await storage.setPreferredSubtitleLang('chs');
      await storage.setPreferredCodec('hevc');

      final reloaded = PlaybackPreferencesStorage(prefs);
      expect(reloaded.defaultSpeed, 1.5);
      expect(reloaded.autoPlayNext, isFalse);
      expect(reloaded.autoMarkWatched, isFalse);
      expect(reloaded.preferredResolution, '2160p');
      expect(reloaded.preferredSubtitleLang, 'chs');
      expect(reloaded.preferredCodec, 'hevc');
    });

    test(
      'persists, trims, and clears preferred subgroup per subjectId',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final storage = PlaybackPreferencesStorage(prefs);

        await storage.setPreferredSubgroup(100, '  桜都字幕组  ');
        await storage.setPreferredSubgroup(200, 'ANi');

        expect(storage.getPreferredSubgroup(100), '桜都字幕组');
        expect(storage.getPreferredSubgroup(200), 'ANi');
        expect(storage.getPreferredSubgroup(300), isNull);

        await storage.setPreferredSubgroup(100, null);
        expect(storage.getPreferredSubgroup(100), isNull);
        expect(storage.getPreferredSubgroup(200), 'ANi');

        await storage.setPreferredSubgroup(200, '   ');
        expect(storage.getPreferredSubgroup(200), isNull);
      },
    );

    test(
      'falls back to defaults on corrupted or unrecognized stored values',
      () async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_default_speed': 'not-a-double',
          'playback_pref_auto_play_next': 'not-a-bool',
          'playback_pref_auto_mark_watched': 123,
          'playback_pref_resolution': '9999p',
          'playback_pref_subtitle_lang': 'jpn',
          'playback_pref_codec': 'vp9',
          'playback_pref_subgroup_42': 999,
        });
        final prefs = await SharedPreferences.getInstance();
        final storage = PlaybackPreferencesStorage(prefs);

        expect(storage.defaultSpeed, 1.0);
        expect(storage.autoPlayNext, isTrue);
        expect(storage.autoMarkWatched, isTrue);
        expect(storage.preferredResolution, '1080p');
        expect(storage.preferredSubtitleLang, 'any');
        expect(storage.preferredCodec, 'any');
        expect(storage.getPreferredSubgroup(42), isNull);
      },
    );

    test('validates enum-like setters and normalizes casing', () async {
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);

      await storage.setPreferredResolution('720P');
      expect(storage.preferredResolution, '720p');

      await storage.setPreferredSubtitleLang('CHT');
      expect(storage.preferredSubtitleLang, 'cht');

      await storage.setPreferredCodec('AVC');
      expect(storage.preferredCodec, 'avc');

      expect(() => storage.setPreferredResolution('360p'), throwsArgumentError);
      expect(
        () => storage.setPreferredSubtitleLang('eng'),
        throwsArgumentError,
      );
      expect(() => storage.setPreferredCodec('av1'), throwsArgumentError);
      expect(() => storage.setDefaultSpeed(0), throwsArgumentError);
    });

    test(
      'playbackPreferencesStorageProvider resolves storage instance',
      () async {
        SharedPreferences.setMockInitialValues({});
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final storage = await container.read(
          playbackPreferencesStorageProvider.future,
        );
        await storage.setPreferredResolution('auto');
        expect(storage.preferredResolution, 'auto');
      },
    );
  });
}
