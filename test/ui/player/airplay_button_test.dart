// test/ui/player/airplay_button_test.dart
import 'package:animeko_flutter/data/play/airplay_cast_channel.dart';
import 'package:animeko_flutter/ui/player/airplay_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAirPlayCastChannel extends Mock implements AirPlayCastChannel {}

void main() {
  late MockAirPlayCastChannel channel;

  setUp(() {
    channel = MockAirPlayCastChannel();
    when(() => channel.events).thenAnswer((_) => const Stream.empty());
    when(
      () => channel.setButtonFrame(
        x: any(named: 'x'),
        y: any(named: 'y'),
        width: any(named: 'width'),
        height: any(named: 'height'),
      ),
    ).thenAnswer((_) async {});
    when(() => channel.setButtonVisible(any())).thenAnswer((_) async {});
  });

  Widget buildButton({
    required bool visible,
    bool isCasting = false,
    String? deviceName,
  }) {
    return ProviderScope(
      overrides: [airPlayCastChannelProvider.overrideWith((ref) => channel)],
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topRight,
            child: AirPlayButton(
              visible: visible,
              isCasting: isCasting,
              deviceName: deviceName,
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'renders AirPlay 投屏 capsule and reports measured frame before setButtonVisible(true)',
    (tester) async {
      final callOrder = <String>[];
      when(
        () => channel.setButtonFrame(
          x: any(named: 'x'),
          y: any(named: 'y'),
          width: any(named: 'width'),
          height: any(named: 'height'),
        ),
      ).thenAnswer((_) async {
        callOrder.add('frame');
      });
      when(() => channel.setButtonVisible(any())).thenAnswer((inv) async {
        callOrder.add('visible:${inv.positionalArguments.single}');
      });

      await tester.pumpWidget(buildButton(visible: true));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('airplay-capsule')), findsOneWidget);
      expect(find.text('AirPlay 投屏'), findsOneWidget);

      final firstVisibleTrue = callOrder.indexOf('visible:true');
      final firstFrame = callOrder.indexOf('frame');
      expect(firstFrame, isNonNegative);
      expect(firstVisibleTrue, greaterThan(firstFrame));

      final captured = verify(
        () => channel.setButtonFrame(
          x: any(named: 'x'),
          y: any(named: 'y'),
          width: captureAny(named: 'width'),
          height: captureAny(named: 'height'),
        ),
      ).captured;
      final reportedWidth = captured[captured.length - 2] as double;
      final reportedHeight = captured[captured.length - 1] as double;
      expect(reportedWidth, greaterThan(60));
      expect(reportedHeight, 34);
    },
  );

  testWidgets('renders active casting capsule with device name when casting', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildButton(visible: true, isCasting: true, deviceName: '客厅电视'),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('airplay-capsule')), findsOneWidget);
    expect(find.text('投屏中 · 客厅电视'), findsOneWidget);
  });

  testWidgets(
    'collapses visual capsule and reports setButtonVisible(false) when not visible',
    (tester) async {
      await tester.pumpWidget(buildButton(visible: false));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('airplay-capsule')), findsNothing);
      verify(
        () => channel.setButtonVisible(false),
      ).called(greaterThanOrEqualTo(1));
      verifyNever(
        () => channel.setButtonFrame(
          x: any(named: 'x'),
          y: any(named: 'y'),
          width: any(named: 'width'),
          height: any(named: 'height'),
        ),
      );
    },
  );

  testWidgets('reports setButtonVisible(false) on dispose', (tester) async {
    await tester.pumpWidget(buildButton(visible: true));
    await tester.pumpAndSettle();
    clearInteractions(channel);

    await tester.pumpWidget(const SizedBox());

    verify(() => channel.setButtonVisible(false)).called(1);
  });

  testWidgets(
    'reports updated visibility via didUpdateWidget when visible changes',
    (tester) async {
      await tester.pumpWidget(buildButton(visible: true));
      await tester.pumpAndSettle();
      clearInteractions(channel);

      await tester.pumpWidget(buildButton(visible: false));
      await tester.pumpAndSettle();

      verify(
        () => channel.setButtonVisible(false),
      ).called(greaterThanOrEqualTo(1));
      verifyNever(
        () => channel.setButtonFrame(
          x: any(named: 'x'),
          y: any(named: 'y'),
          width: any(named: 'width'),
          height: any(named: 'height'),
        ),
      );
    },
  );
}
