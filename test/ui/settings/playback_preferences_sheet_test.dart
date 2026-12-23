// test/ui/settings/playback_preferences_sheet_test.dart
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/domain/settings/playback_speed_controller.dart';
import 'package:animeko_flutter/ui/settings/playback_preferences_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingPlaybackSpeedController extends PlaybackSpeedController {
  double? recordedSpeed;

  @override
  Future<double> build() async => 1.0;

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    recordedSpeed = speed;
    state = AsyncData(speed);
  }
}

void main() {
  testWidgets(
    'PlaybackPreferencesSection renders stored values and persists changes',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'playback_pref_default_speed': 1.25,
        'playback_pref_auto_play_next': true,
        'playback_pref_auto_mark_watched': true,
        'playback_pref_resolution': '1080p',
        'playback_pref_subtitle_lang': 'any',
        'playback_pref_codec': 'any',
      });
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);
      final speedController = _RecordingPlaybackSpeedController();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => storage,
            ),
            playbackSpeedControllerProvider.overrideWith(() => speedController),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: const [PlaybackPreferencesSection()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1.25x'), findsOneWidget);
      expect(find.text('1080p'), findsOneWidget);

      // Change default playback speed to 1.5x via modal sheet.
      await tester.tap(find.text('默认播放倍速'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();

      expect(storage.defaultSpeed, 1.5);
      expect(speedController.recordedSpeed, 1.5);
      expect(find.text('1.5x'), findsOneWidget);

      // Toggle auto-play next episode off.
      await tester.tap(find.widgetWithText(SwitchListTile, '自动连播下一集'));
      await tester.pumpAndSettle();
      expect(storage.autoPlayNext, isFalse);

      // Toggle auto-skip OP and auto-skip ED on.
      expect(storage.autoSkipOp, isFalse);
      expect(storage.autoSkipEd, isFalse);
      expect(find.text('自动跳过片头 (OP)'), findsOneWidget);
      expect(find.text('识别到片头区间时自动跳过（关闭时显示浮动跳过按钮）'), findsOneWidget);
      expect(find.text('自动跳过片尾 (ED)'), findsOneWidget);
      expect(find.text('自动跳过片尾并智能保留片尾彩蛋（C-Part）'), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-auto-skip-op')));
      await tester.pumpAndSettle();
      expect(storage.autoSkipOp, isTrue);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const Key('settings-auto-skip-op')),
            )
            .value,
        isTrue,
      );

      await tester.tap(find.byKey(const Key('settings-auto-skip-ed')));
      await tester.pumpAndSettle();
      expect(storage.autoSkipEd, isTrue);
      expect(
        tester
            .widget<SwitchListTile>(
              find.byKey(const Key('settings-auto-skip-ed')),
            )
            .value,
        isTrue,
      );

      // Toggle 85% auto-mark Bangumi watched off.
      await tester.tap(
        find.widgetWithText(SwitchListTile, '自动同步 Bangumi 看过状态'),
      );
      await tester.pumpAndSettle();
      expect(storage.autoMarkWatched, isFalse);

      // Change preferred resolution to 2160p (4K).
      await tester.ensureVisible(find.text('首选清晰度'));
      await tester.tap(find.text('首选清晰度'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2160p (4K)'));
      await tester.pumpAndSettle();
      expect(storage.preferredResolution, '2160p');
      expect(find.text('2160p (4K)'), findsOneWidget);

      // Change preferred subtitle language to Simplified Chinese.
      await tester.ensureVisible(find.text('首选字幕语言'));
      await tester.tap(find.text('首选字幕语言'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('简体中文'));
      await tester.pumpAndSettle();
      expect(storage.preferredSubtitleLang, 'chs');
      expect(find.text('简体中文'), findsOneWidget);

      // Change preferred codec to AVC (H.264).
      await tester.ensureVisible(find.text('首选编码'));
      await tester.tap(find.text('首选编码'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AVC (H.264 兼容性优先/投屏推荐)'));
      await tester.pumpAndSettle();
      expect(storage.preferredCodec, 'avc');
      expect(find.text('AVC (H.264 兼容性优先/投屏推荐)'), findsOneWidget);
    },
  );

  testWidgets(
    'shows Anime4K default preset tile, opens picker with descriptions, and persists selection',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => storage,
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: const [PlaybackPreferencesSection()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final anime4kTile = find.byKey(const Key('settings-anime4k-tile'));
      await tester.ensureVisible(anime4kTile);
      await tester.pumpAndSettle();
      expect(anime4kTile, findsOneWidget);
      expect(find.text('Anime4K 实时超分默认档位'), findsOneWidget);
      expect(find.text(Anime4kPreset.off.label), findsOneWidget);

      await tester.tap(anime4kTile);
      await tester.pumpAndSettle();

      for (final preset in Anime4kPreset.values) {
        expect(find.text(preset.label), findsWidgets);
        expect(find.text(preset.description), findsOneWidget);
      }

      await tester.tap(find.text(Anime4kPreset.balanced.label));
      await tester.pumpAndSettle();

      expect(storage.getAnime4kPreset(), Anime4kPreset.balanced);
      expect(find.text(Anime4kPreset.balanced.label), findsOneWidget);
    },
  );

  testWidgets(
    'shows subtitle style summary tile and resets custom subtitle style to defaults on tap',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);
      await storage.setSubtitleStyle(
        const SubtitleStylePreferences(
          fontSize: 62,
          borderSize: 4.0,
          verticalPosition: 88,
          colorArgb: SubtitleStylePreferences.warmYellowArgb,
          backgroundOpacity: 0.4,
          overrideAss: true,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackPreferencesStorageProvider.overrideWith(
              (ref) async => storage,
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ListView(children: const [PlaybackPreferencesSection()]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final subtitleTile = find.byKey(
        const Key('settings-subtitle-style-tile'),
      );
      await tester.ensureVisible(subtitleTile);
      await tester.pumpAndSettle();
      expect(subtitleTile, findsOneWidget);
      expect(find.textContaining('62'), findsOneWidget);

      await tester.tap(subtitleTile);
      await tester.pumpAndSettle();

      expect(storage.getSubtitleStyle(), SubtitleStylePreferences.defaults);
      expect(find.textContaining('48'), findsOneWidget);
    },
  );
}
