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
}
