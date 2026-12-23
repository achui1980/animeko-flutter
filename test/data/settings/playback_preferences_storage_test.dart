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
      expect(storage.getAnime4kPreset(), Anime4kPreset.off);
      expect(storage.getSubtitleStyle(), SubtitleStylePreferences.defaults);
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

    test('exposes expected Anime4kPreset labels and descriptions', () {
      expect(Anime4kPreset.off.label, '关闭');
      expect(Anime4kPreset.off.description, '原始画面输出，不启用超分着色器');
      expect(Anime4kPreset.lite.label, '轻量（低功耗）');
      expect(
        Anime4kPreset.lite.description,
        'Clamp + Restore S + Upscale S，适合笔记本省电或低配设备',
      );
      expect(Anime4kPreset.balanced.label, '均衡（推荐）');
      expect(
        Anime4kPreset.balanced.description,
        'Clamp + Restore M + Upscale M，画质与功耗平衡',
      );
      expect(Anime4kPreset.hq.label, '高画质（桌面独显 / M系芯片）');
      expect(
        Anime4kPreset.hq.description,
        'Mode A (HQ)：Clamp + Restore VL + Upscale VL + AutoDownscale',
      );
    });

    test(
      'persists Anime4kPreset and falls back to off when unrecognized',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final storage = PlaybackPreferencesStorage(prefs);

        for (final preset in Anime4kPreset.values) {
          await storage.setAnime4kPreset(preset);
          expect(PlaybackPreferencesStorage(prefs).getAnime4kPreset(), preset);
        }

        await prefs.setString('playback_pref_anime4k_preset', 'ultra_9000');
        expect(storage.getAnime4kPreset(), Anime4kPreset.off);
      },
    );

    test(
      'SubtitleStylePreferences supports copyWith, equality, and toMpvProperties',
      () {
        const defaults = SubtitleStylePreferences.defaults;
        expect(defaults.fontSize, 48);
        expect(defaults.borderSize, 2.5);
        expect(defaults.verticalPosition, 100);
        expect(defaults.colorArgb, 0xFFFFFFFF);
        expect(defaults.backgroundOpacity, 0.0);
        expect(defaults.overrideAss, isFalse);

        expect(defaults.toMpvProperties(), {
          'sub-font-size': '48',
          'sub-border-size': '2.5',
          'sub-pos': '100',
          'sub-color': '#FFFFFFFF',
          'sub-border-color': '#FF000000',
          'sub-back-color': '#00000000',
          'sub-ass-override': 'yes',
        });

        final custom = defaults.copyWith(
          fontSize: 60,
          borderSize: 3.2,
          verticalPosition: 88,
          colorArgb: 0xFFFFE066,
          backgroundOpacity: 0.85,
          overrideAss: true,
        );
        expect(custom, isNot(equals(defaults)));
        expect(
          custom,
          equals(
            const SubtitleStylePreferences(
              fontSize: 60,
              borderSize: 3.2,
              verticalPosition: 88,
              colorArgb: 0xFFFFE066,
              backgroundOpacity: 0.85,
              overrideAss: true,
            ),
          ),
        );
        expect(
          custom.hashCode,
          const SubtitleStylePreferences(
            fontSize: 60,
            borderSize: 3.2,
            verticalPosition: 88,
            colorArgb: 0xFFFFE066,
            backgroundOpacity: 0.85,
            overrideAss: true,
          ).hashCode,
        );
        expect(custom.toMpvProperties(), {
          'sub-font-size': '60',
          'sub-border-size': '3.2',
          'sub-pos': '88',
          'sub-color': '#FFFFE066',
          'sub-border-color': '#FF000000',
          'sub-back-color': '#D9000000',
          'sub-ass-override': 'force',
        });
      },
    );

    test(
      'persists SubtitleStylePreferences, clamps ranges, and recovers from bad values',
      () async {
        final prefs = await SharedPreferences.getInstance();
        final storage = PlaybackPreferencesStorage(prefs);

        const style = SubtitleStylePreferences(
          fontSize: 56,
          borderSize: 1.5,
          verticalPosition: 92,
          colorArgb: 0xFF80E5FF,
          backgroundOpacity: 0.45,
          overrideAss: true,
        );
        await storage.setSubtitleStyle(style);
        expect(PlaybackPreferencesStorage(prefs).getSubtitleStyle(), style);

        // Out-of-range values are clamped on write/read.
        await storage.setSubtitleStyle(
          const SubtitleStylePreferences(
            fontSize: 120,
            borderSize: 9.0,
            verticalPosition: 20,
            colorArgb: 0xFFB2F2BB,
            backgroundOpacity: 1.0,
            overrideAss: false,
          ),
        );
        final clamped = PlaybackPreferencesStorage(prefs).getSubtitleStyle();
        expect(clamped.fontSize, 72);
        expect(clamped.borderSize, 5.0);
        expect(clamped.verticalPosition, 70);
        expect(clamped.colorArgb, 0xFFB2F2BB);
        expect(clamped.backgroundOpacity, 0.85);
        expect(clamped.overrideAss, isFalse);

        // Corrupted raw values fall back to defaults per field.
        SharedPreferences.setMockInitialValues({
          'playback_pref_sub_font_size': 'huge',
          'playback_pref_sub_border_size': double.nan,
          'playback_pref_sub_vertical_pos': 'bottom',
          'playback_pref_sub_color_argb': 'yellow',
          'playback_pref_sub_bg_opacity': 'opaque',
          'playback_pref_sub_override_ass': 1,
        });
        final corruptedPrefs = await SharedPreferences.getInstance();
        expect(
          PlaybackPreferencesStorage(corruptedPrefs).getSubtitleStyle(),
          SubtitleStylePreferences.defaults,
        );
      },
    );
  });

  group('autoSkipOp, autoSkipEd, and per-subject OP span', () {
    test(
      'defaults autoSkipOp/Ed to false and subject OP span to 85s',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final storage = PlaybackPreferencesStorage(prefs);

        expect(storage.autoSkipOp, isFalse);
        expect(storage.getAutoSkipOp(), isFalse);
        expect(storage.autoSkipEd, isFalse);
        expect(storage.getAutoSkipEd(), isFalse);
        expect(storage.getSubjectOpSpanSec(400602), 85);

        await storage.setAutoSkipOp(true);
        await storage.setAutoSkipEd(true);
        await storage.setSubjectOpSpanSec(400602, 92);
        expect(storage.autoSkipOp, isTrue);
        expect(storage.getAutoSkipOp(), isTrue);
        expect(storage.autoSkipEd, isTrue);
        expect(storage.getAutoSkipEd(), isTrue);
        expect(storage.getSubjectOpSpanSec(400602), 92);
        expect(storage.getSubjectOpSpanSec(999999), 85);

        // Clamps out-of-range OP spans to 30..180s.
        await storage.setSubjectOpSpanSec(400602, 10);
        expect(storage.getSubjectOpSpanSec(400602), 30);
        await storage.setSubjectOpSpanSec(400602, 400);
        expect(storage.getSubjectOpSpanSec(400602), 180);
      },
    );

    test(
      'clamps out-of-range raw stored OP span and falls back on corrupted types',
      () async {
        SharedPreferences.setMockInitialValues({
          'playback_pref_auto_skip_op': 'not-a-bool',
          'playback_pref_auto_skip_ed': 1,
          'playback_pref_op_span_101': 5,
          'playback_pref_op_span_102': 999,
          'playback_pref_op_span_103': 'not-an-int',
        });
        final prefs = await SharedPreferences.getInstance();
        final storage = PlaybackPreferencesStorage(prefs);

        expect(storage.autoSkipOp, isFalse);
        expect(storage.autoSkipEd, isFalse);
        expect(storage.getSubjectOpSpanSec(101), 30);
        expect(storage.getSubjectOpSpanSec(102), 180);
        expect(storage.getSubjectOpSpanSec(103), 85);
      },
    );
  });
}
