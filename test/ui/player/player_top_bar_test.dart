// test/ui/player/player_top_bar_test.dart
import 'package:animeko_flutter/ui/player/airplay_button.dart';
import 'package:animeko_flutter/ui/player/player_top_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'shows title, source badge, and unified cast capsule that opens CastDeviceSheet on tap',
    (tester) async {
      var backTapped = false;
      var castSheetOpened = false;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlayerTopBar(
                title: '葬送的芙莉莲 · 01',
                sourceBadge: '稀饭动漫',
                onBack: () => backTapped = true,
                castButtonVisible: true,
                onOpenCastSheet: () => castSheetOpened = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('葬送的芙莉莲 · 01'), findsOneWidget);
      expect(find.byKey(const Key('player-source-badge')), findsOneWidget);
      expect(find.text('稀饭动漫'), findsOneWidget);
      expect(find.byType(AirPlayButton), findsNothing);

      final castButton = find.byKey(const Key('cast-top-bar-button'));
      expect(castButton, findsOneWidget);
      expect(find.text('投屏'), findsOneWidget);
      expect(find.byIcon(Icons.cast_rounded), findsOneWidget);
      // Screenshot icon no longer crowds the top bar next to cast button.
      expect(find.byIcon(Icons.camera_alt), findsNothing);

      await tester.tap(castButton);
      expect(castSheetOpened, isTrue);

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

  testWidgets('renders active casting device status in top-bar cast capsule', (
    tester,
  ) async {
    var castSheetOpened = false;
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
              onOpenCastSheet: () => castSheetOpened = true,
            ),
          ),
        ),
      ),
    );

    final castButton = find.byKey(const Key('cast-top-bar-button'));
    expect(castButton, findsOneWidget);
    expect(find.text('投屏中 · Apple TV'), findsOneWidget);
    expect(find.byIcon(Icons.cast_connected_rounded), findsOneWidget);

    await tester.tap(castButton);
    expect(castSheetOpened, isTrue);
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

      expect(find.byKey(const Key('cast-top-bar-button')), findsNothing);
      final hintBtn = find.byKey(const Key('unsupported-cast-button'));
      expect(hintBtn, findsOneWidget);
      expect(find.text('不可投屏'), findsOneWidget);
      await tester.tap(hintBtn);
      expect(tapped, isTrue);
    },
  );
}
