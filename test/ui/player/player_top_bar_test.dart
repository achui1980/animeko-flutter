// test/ui/player/player_top_bar_test.dart
import 'package:animeko_flutter/ui/player/airplay_button.dart';
import 'package:animeko_flutter/ui/player/player_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'shows title, source badge, and dedicates right corner exclusively to AirPlay capsule',
    (tester) async {
      var backTapped = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlayerTopBar(
                title: '葬送的芙莉莲 · 01',
                sourceBadge: '稀饭动漫',
                onBack: () => backTapped = true,
                castButtonVisible: true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('葬送的芙莉莲 · 01'), findsOneWidget);
      expect(find.byKey(const Key('player-source-badge')), findsOneWidget);
      expect(find.text('稀饭动漫'), findsOneWidget);
      expect(find.text('AirPlay 投屏'), findsOneWidget);
      // Screenshot icon no longer crowds the top bar next to AirPlay.
      expect(find.byIcon(Icons.camera_alt), findsNothing);

      await tester.tap(find.byIcon(Icons.arrow_back));
      expect(backTapped, isTrue);
    },
  );

  testWidgets(
    'ellipsizes a long title instead of overflowing on narrow width',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 280,
                child: PlayerTopBar(
                  title: '一个非常非常非常非常非常非常长的剧集标题用于测试省略号效果',
                  sourceBadge: '稀饭动漫',
                  onBack: () {},
                  castButtonVisible: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isNull);
      final textWidget = tester.widget<Text>(
        find.text('一个非常非常非常非常非常非常长的剧集标题用于测试省略号效果'),
      );
      expect(textWidget.maxLines, 1);
      expect(textWidget.overflow, TextOverflow.ellipsis);
    },
  );

  testWidgets('renders active casting device status in AirPlay capsule', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PlayerTopBar(
              title: '测试标题',
              onBack: () {},
              castButtonVisible: true,
              isCasting: true,
              castingDeviceName: 'Apple TV',
            ),
          ),
        ),
      ),
    );

    expect(find.byType(AirPlayButton), findsOneWidget);
    expect(find.text('投屏中 · Apple TV'), findsOneWidget);
  });

  testWidgets(
    'shows labeled unsupported-cast capsule when castButtonVisible is false and callback provided',
    (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlayerTopBar(
                title: '测试标题',
                onBack: () {},
                castButtonVisible: false,
                onUnsupportedCastTap: () => tapped = true,
              ),
            ),
          ),
        ),
      );

      final hintBtn = find.byKey(const Key('unsupported-cast-button'));
      expect(hintBtn, findsOneWidget);
      expect(find.text('不可投屏'), findsOneWidget);
      await tester.tap(hintBtn);
      expect(tapped, isTrue);
    },
  );
}
