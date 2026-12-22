import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/ui/player/track_switch_sheet.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

import 'fake_platform_player.dart';

void main() {
  late FakePlatformPlayer fakePlatform;
  late Player player;

  setUp(() {
    fakePlatform = FakePlatformPlayer();
    player = Player(platformPlayer: fakePlatform);
  });

  tearDown(() async {
    await player.dispose();
  });

  Widget wrap(Widget child) {
    return MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: Scaffold(body: child),
    );
  }

  testWidgets(
    'lists embedded subtitle tracks (title ?? language ?? id) and switches or disables subtitles',
    (tester) async {
      final subChs = SubtitleTrack('1', '简体中文', 'chi');
      final subLangOnly = SubtitleTrack('2', null, 'jpn');
      final subIdOnly = SubtitleTrack('3', '', null);
      fakePlatform.emitTracks(
        Tracks(
          subtitle: [
            SubtitleTrack.auto(),
            SubtitleTrack.no(),
            subChs,
            subLangOnly,
            subIdOnly,
          ],
        ),
        activeTrack: Track(subtitle: subChs),
      );

      await tester.pumpWidget(wrap(TrackSwitchSheet(player: player)));

      expect(find.text('关闭字幕'), findsOneWidget);
      expect(find.text('简体中文'), findsOneWidget);
      expect(find.text('jpn'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);

      await tester.tap(find.text('jpn'));
      await tester.pump();
      expect(player.state.track.subtitle, subLangOnly);

      await tester.tap(find.text('关闭字幕'));
      await tester.pump();
      expect(player.state.track.subtitle, SubtitleTrack.no());
    },
  );

  testWidgets(
    'loads external .ass/.srt subtitle via file picker using SubtitleTrack.uri',
    (tester) async {
      fakePlatform.emitTracks(
        Tracks(subtitle: [SubtitleTrack.auto(), SubtitleTrack.no()]),
        activeTrack: Track(subtitle: SubtitleTrack.no()),
      );

      await tester.pumpWidget(
        wrap(
          TrackSwitchSheet(
            player: player,
            pickSubtitleFile: () async => XFile('/tmp/episode01.sc.ass'),
          ),
        ),
      );

      await tester.tap(find.text('加载外挂字幕...'));
      await tester.pump();

      expect(player.state.track.subtitle.id, '/tmp/episode01.sc.ass');
      expect(player.state.track.subtitle.uri, isTrue);
      expect(find.text('episode01.sc.ass'), findsOneWidget);
    },
  );

  testWidgets(
    'adjusts sub-delay (-0.5s / reset 0.0s / +0.5s) and swallows mock player property errors',
    (tester) async {
      double? reportedDelay;
      await tester.pumpWidget(
        wrap(
          TrackSwitchSheet(
            player: player,
            initialSubDelay: 0.0,
            onSubDelayChanged: (value) => reportedDelay = value,
          ),
        ),
      );

      await tester.tap(find.text('-0.5s'));
      await tester.pump();
      expect(fakePlatform.properties['sub-delay'], '-0.5');
      expect(reportedDelay, -0.5);
      expect(find.textContaining('-0.5s'), findsWidgets);

      await tester.tap(find.text('+0.5s'));
      await tester.pump();
      await tester.tap(find.text('+0.5s'));
      await tester.pump();
      expect(fakePlatform.properties['sub-delay'], '0.5');
      expect(reportedDelay, 0.5);

      await tester.tap(find.text('重置(0.0s)'));
      await tester.pump();
      expect(fakePlatform.properties['sub-delay'], '0.0');
      expect(reportedDelay, 0.0);

      // Ensure non-NativePlayer / throwing platform does not throw.
      fakePlatform.throwOnPropertyAccess = true;
      await tester.tap(find.text('+0.5s'));
      await tester.pump();
      expect(reportedDelay, 0.5);
    },
  );

  testWidgets('lists audio tracks and switches active audio track', (
    tester,
  ) async {
    final audioJpn = AudioTrack('1', '日语原声', 'jpn');
    final audioChs = AudioTrack('2', '国语配音', 'chi');
    fakePlatform.emitTracks(
      Tracks(audio: [AudioTrack.auto(), AudioTrack.no(), audioJpn, audioChs]),
      activeTrack: Track(audio: audioJpn),
    );

    await tester.pumpWidget(wrap(TrackSwitchSheet(player: player)));

    // Scroll down if needed so audio section is visible.
    await tester.scrollUntilVisible(find.text('国语配音'), 120);
    expect(find.text('日语原声'), findsOneWidget);
    expect(find.text('国语配音'), findsOneWidget);

    await tester.tap(find.text('国语配音'));
    await tester.pump();
    expect(player.state.track.audio, audioChs);
  });

  testWidgets(
    'omits subtitle style and Anime4K sections when optional callbacks are not provided',
    (tester) async {
      await tester.pumpWidget(wrap(TrackSwitchSheet(player: player)));

      expect(find.byKey(const Key('subtitle-style-section')), findsNothing);
      expect(find.byKey(const Key('player-anime4k-selector')), findsNothing);
    },
  );

  testWidgets(
    'renders subtitle style controls, updates mpv properties live, and resets to defaults',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      SubtitleStylePreferences latestStyle = SubtitleStylePreferences.defaults;

      await tester.pumpWidget(
        wrap(
          TrackSwitchSheet(
            player: player,
            subtitleStyle: latestStyle,
            onSubtitleStyleChanged: (next) => latestStyle = next,
          ),
        ),
      );

      expect(find.byKey(const Key('subtitle-style-section')), findsOneWidget);

      // Adjust font size slider.
      final fontSlider = tester.widget<Slider>(
        find.byKey(const Key('subtitle-font-size-slider')),
      );
      fontSlider.onChanged!(60);
      await tester.pump();
      expect(latestStyle.fontSize, 60);
      expect(fakePlatform.properties['sub-font-size'], '60');

      // Adjust vertical position slider.
      final posSlider = tester.widget<Slider>(
        find.byKey(const Key('subtitle-pos-slider')),
      );
      posSlider.onChanged!(88);
      await tester.pump();
      expect(latestStyle.verticalPosition, 88);
      expect(fakePlatform.properties['sub-pos'], '88');

      // Adjust border thickness slider.
      final borderSlider = tester.widget<Slider>(
        find.byKey(const Key('subtitle-border-slider')),
      );
      borderSlider.onChanged!(4.0);
      await tester.pump();
      expect(latestStyle.borderSize, 4.0);
      expect(fakePlatform.properties['sub-border-size'], '4.0');

      // Adjust background opacity slider.
      final bgSlider = tester.widget<Slider>(
        find.byKey(const Key('subtitle-bg-opacity-slider')),
      );
      bgSlider.onChanged!(0.5);
      await tester.pump();
      expect(latestStyle.backgroundOpacity, closeTo(0.5, 0.01));
      expect(fakePlatform.properties['sub-back-color'], '#80000000');

      // Select Warm Yellow color swatch.
      final warmYellowFinder = find.byKey(
        const Key('subtitle-color-0xFFFFE066'),
      );
      await tester.ensureVisible(warmYellowFinder);
      await tester.tap(warmYellowFinder);
      await tester.pump();
      expect(latestStyle.colorArgb, SubtitleStylePreferences.warmYellowArgb);
      expect(fakePlatform.properties['sub-color'], '#FFFFE066');

      // Toggle override ASS switch.
      final assSwitchFinder = find.byKey(
        const Key('subtitle-override-ass-switch'),
      );
      await tester.ensureVisible(assSwitchFinder);
      await tester.tap(assSwitchFinder);
      await tester.pump();
      expect(latestStyle.overrideAss, isTrue);
      expect(fakePlatform.properties['sub-ass-override'], 'force');

      // Reset button restores defaults.
      final resetFinder = find.byKey(const Key('subtitle-style-reset-button'));
      await tester.ensureVisible(resetFinder);
      await tester.tap(resetFinder);
      await tester.pump();
      expect(latestStyle, SubtitleStylePreferences.defaults);
      expect(fakePlatform.properties['sub-font-size'], '48');
      expect(fakePlatform.properties['sub-color'], '#FFFFFFFF');
      expect(fakePlatform.properties['sub-ass-override'], 'yes');
    },
  );

  testWidgets(
    'renders Anime4K selector in TrackSwitchSheet and emits preset changes',
    (tester) async {
      Anime4kPreset selected = Anime4kPreset.off;

      await tester.pumpWidget(
        wrap(
          TrackSwitchSheet(
            player: player,
            anime4kPreset: selected,
            onAnime4kPresetChanged: (preset) => selected = preset,
          ),
        ),
      );

      final selectorFinder = find.byKey(const Key('player-anime4k-selector'));
      await tester.scrollUntilVisible(selectorFinder, 120);
      expect(selectorFinder, findsOneWidget);

      await tester.tap(find.text('均衡'));
      await tester.pump();
      expect(selected, Anime4kPreset.balanced);

      await tester.tap(find.text('高画质'));
      await tester.pump();
      expect(selected, Anime4kPreset.hq);
    },
  );
}
