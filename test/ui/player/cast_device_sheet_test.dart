// test/ui/player/cast_device_sheet_test.dart
import 'dart:async';

import 'package:animeko_flutter/data/play/airplay_cast_channel.dart';
import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:animeko_flutter/data/play/dlna_cast_engine.dart';
import 'package:animeko_flutter/data/play/dlna_discovery_service.dart';
import 'package:animeko_flutter/data/play/dlna_models.dart';
import 'package:animeko_flutter/platform/platform_info.dart';
import 'package:animeko_flutter/ui/player/airplay_button.dart';
import 'package:animeko_flutter/ui/player/cast_device_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockDlnaDiscoveryService extends Mock implements DlnaDiscoveryService {}

class _MockAirPlayCastChannel extends Mock implements AirPlayCastChannel {}

class _MockDlnaCastEngine extends Mock implements DlnaCastEngine {}

const _xiaomiTv = DlnaDevice(
  usn: 'uuid:xiaomi-tv-1',
  friendlyName: '客厅小米电视',
  modelName: 'MiTV-55',
  locationUrl: 'http://192.168.1.20:49152/description.xml',
  avTransportControlUrl: 'http://192.168.1.20:49152/upnp/control/AVTransport1',
);

const _sonyTv = DlnaDevice(
  usn: 'uuid:sony-tv-2',
  friendlyName: '书房索尼电视',
  modelName: 'BRAVIA XR',
  locationUrl: 'http://192.168.1.21:52323/dmr.xml',
  avTransportControlUrl: 'http://192.168.1.21:52323/upnp/control/AVTransport',
);

void main() {
  late _MockDlnaDiscoveryService discoveryService;
  late _MockAirPlayCastChannel airPlayChannel;
  late _MockDlnaCastEngine dlnaEngine;
  late StreamController<CastEvent> airPlayEvents;
  late StreamController<CastEvent> dlnaEvents;

  setUpAll(() {
    registerFallbackValue(Duration.zero);
  });

  setUp(() {
    discoveryService = _MockDlnaDiscoveryService();
    airPlayChannel = _MockAirPlayCastChannel();
    dlnaEngine = _MockDlnaCastEngine();
    airPlayEvents = StreamController<CastEvent>.broadcast();
    dlnaEvents = StreamController<CastEvent>.broadcast();

    when(() => airPlayChannel.events).thenAnswer((_) => airPlayEvents.stream);
    when(() => airPlayChannel.setButtonVisible(any())).thenAnswer((_) async {});
    when(
      () => airPlayChannel.setButtonFrame(
        x: any(named: 'x'),
        y: any(named: 'y'),
        width: any(named: 'width'),
        height: any(named: 'height'),
      ),
    ).thenAnswer((_) async {});
    when(() => dlnaEngine.events).thenAnswer((_) => dlnaEvents.stream);
    when(() => dlnaEngine.activeDevice).thenReturn(null);
  });

  tearDown(() async {
    await airPlayEvents.close();
    await dlnaEvents.close();
  });

  Widget buildHarness({
    required PlatformInfo platform,
    required ValueChanged<DlnaDevice> onSelectDlnaDevice,
    VoidCallback? onDisconnect,
  }) {
    return ProviderScope(
      overrides: [
        platformInfoProvider.overrideWithValue(platform),
        dlnaDiscoveryServiceProvider.overrideWithValue(discoveryService),
        airPlayCastChannelProvider.overrideWithValue(airPlayChannel),
        dlnaCastEngineProvider.overrideWithValue(dlnaEngine),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: CastDeviceSheet(
            onSelectDlnaDevice: onSelectDlnaDevice,
            onDisconnect: onDisconnect,
          ),
        ),
      ),
    );
  }

  for (final platform in const [
    PlatformInfo(os: 'windows', arch: 'x64'),
    PlatformInfo(os: 'android', arch: 'arm64'),
  ]) {
    testWidgets(
      'on ${platform.os}: hides AirPlay section, lists DLNA devices, and invokes onSelectDlnaDevice',
      (tester) async {
        when(
          () => discoveryService.discover(timeout: any(named: 'timeout')),
        ).thenAnswer((_) => Stream.value(const [_xiaomiTv, _sonyTv]));

        DlnaDevice? selected;
        await tester.pumpWidget(
          buildHarness(
            platform: platform,
            onSelectDlnaDevice: (device) => selected = device,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('cast-device-sheet')), findsOneWidget);
        expect(find.text('选择投屏设备'), findsOneWidget);
        expect(find.byType(AirPlayButton), findsNothing);
        expect(find.text('系统隔空播放 (AirPlay)'), findsNothing);
        expect(find.text('客厅小米电视'), findsOneWidget);
        expect(find.text('书房索尼电视'), findsOneWidget);

        await tester.tap(find.text('客厅小米电视'));
        expect(selected, _xiaomiTv);
      },
    );
  }

  testWidgets('on macOS: renders both AirPlay section and DLNA device list', (
    tester,
  ) async {
    when(
      () => discoveryService.discover(timeout: any(named: 'timeout')),
    ).thenAnswer((_) => Stream.value(const [_xiaomiTv, _sonyTv]));

    await tester.pumpWidget(
      buildHarness(
        platform: const PlatformInfo(os: 'macos', arch: 'arm64'),
        onSelectDlnaDevice: (_) {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('系统隔空播放 (AirPlay)'), findsOneWidget);
    expect(find.byType(AirPlayButton), findsOneWidget);
    expect(find.text('客厅小米电视'), findsOneWidget);
    expect(find.text('书房索尼电视'), findsOneWidget);
  });

  testWidgets(
    'on macOS modal sheet: defers native AirPlay overlay until route settles and auto-pops on AirPlay activation',
    (tester) async {
      when(
        () => discoveryService.discover(timeout: any(named: 'timeout')),
      ).thenAnswer((_) => Stream.value(const [_xiaomiTv]));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            platformInfoProvider.overrideWithValue(
              const PlatformInfo(os: 'macos', arch: 'arm64'),
            ),
            dlnaDiscoveryServiceProvider.overrideWithValue(discoveryService),
            airPlayCastChannelProvider.overrideWithValue(airPlayChannel),
            dlnaCastEngineProvider.overrideWithValue(dlnaEngine),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: context,
                      builder: (_) =>
                          CastDeviceSheet(onSelectDlnaDevice: (_) {}),
                    );
                  },
                  child: const Text('打开投屏'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开投屏'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // While modal sheet animation is in flight, native overlay stays hidden.
      verify(
        () => airPlayChannel.setButtonVisible(false),
      ).called(greaterThanOrEqualTo(1));
      verifyNever(() => airPlayChannel.setButtonVisible(true));
      verifyNever(
        () => airPlayChannel.setButtonFrame(
          x: any(named: 'x'),
          y: any(named: 'y'),
          width: any(named: 'width'),
          height: any(named: 'height'),
        ),
      );

      await tester.pumpAndSettle();

      // Once settled, native overlay is made visible with final coordinates.
      verify(
        () => airPlayChannel.setButtonVisible(true),
      ).called(greaterThanOrEqualTo(1));
      verify(
        () => airPlayChannel.setButtonFrame(
          x: any(named: 'x'),
          y: any(named: 'y'),
          width: any(named: 'width'),
          height: any(named: 'height'),
        ),
      ).called(greaterThanOrEqualTo(1));

      // AirPlay becoming active while sheet is open automatically pops it
      // and hides the native overlay on dispose.
      clearInteractions(airPlayChannel);
      airPlayEvents.add(
        const CastEvent(type: CastEventType.activated, deviceName: 'Apple TV'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CastDeviceSheet), findsNothing);
      verify(
        () => airPlayChannel.setButtonVisible(false),
      ).called(greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'tapping cast-rescan-button restarts discovery and updates the device list',
    (tester) async {
      var discoverCalls = 0;
      when(
        () => discoveryService.discover(timeout: any(named: 'timeout')),
      ).thenAnswer((_) {
        discoverCalls += 1;
        if (discoverCalls == 1) {
          return Stream.value(const [_xiaomiTv]);
        }
        return Stream.value(const [_sonyTv]);
      });

      await tester.pumpWidget(
        buildHarness(
          platform: const PlatformInfo(os: 'windows', arch: 'x64'),
          onSelectDlnaDevice: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      expect(discoverCalls, 1);
      expect(find.text('客厅小米电视'), findsOneWidget);
      expect(find.text('书房索尼电视'), findsNothing);

      final rescanButton = find.byKey(const Key('cast-rescan-button'));
      expect(rescanButton, findsOneWidget);
      expect(find.text('重新扫描'), findsOneWidget);

      await tester.tap(rescanButton);
      await tester.pumpAndSettle();

      expect(discoverCalls, 2);
      expect(find.text('客厅小米电视'), findsNothing);
      expect(find.text('书房索尼电视'), findsOneWidget);
    },
  );

  testWidgets('shows empty LAN hint once scan finishes with no devices', (
    tester,
  ) async {
    when(
      () => discoveryService.discover(timeout: any(named: 'timeout')),
    ).thenAnswer((_) => const Stream<List<DlnaDevice>>.empty());

    await tester.pumpWidget(
      buildHarness(
        platform: const PlatformInfo(os: 'android', arch: 'arm64'),
        onSelectDlnaDevice: (_) {},
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('未发现局域网投屏设备，请确认电视/盒子与当前设备处于同一 Wi-Fi 并已开启 DLNA 投屏'),
      findsOneWidget,
    );
  });

  testWidgets(
    'shows active device banner and sheet-cast-disconnect-button when casting',
    (tester) async {
      when(
        () => discoveryService.discover(timeout: any(named: 'timeout')),
      ).thenAnswer((_) => Stream.value(const [_xiaomiTv]));

      var disconnected = false;
      await tester.pumpWidget(
        buildHarness(
          platform: const PlatformInfo(os: 'windows', arch: 'x64'),
          onSelectDlnaDevice: (_) {},
          onDisconnect: () => disconnected = true,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('sheet-cast-disconnect-button')),
        findsNothing,
      );

      dlnaEvents.add(
        const CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视'),
      );
      await tester.pumpAndSettle();

      expect(find.text('当前正在投屏到 客厅小米电视'), findsOneWidget);
      final disconnectButton = find.byKey(
        const Key('sheet-cast-disconnect-button'),
      );
      expect(disconnectButton, findsOneWidget);
      expect(find.text('结束投屏'), findsOneWidget);

      await tester.tap(disconnectButton);
      expect(disconnected, isTrue);
    },
  );

  testWidgets('cancels DLNA discovery subscription when sheet is disposed', (
    tester,
  ) async {
    var cancelled = false;
    final discoveryController = StreamController<List<DlnaDevice>>(
      onCancel: () => cancelled = true,
    );
    addTearDown(discoveryController.close);

    when(
      () => discoveryService.discover(timeout: any(named: 'timeout')),
    ).thenAnswer((_) => discoveryController.stream);

    await tester.pumpWidget(
      buildHarness(
        platform: const PlatformInfo(os: 'windows', arch: 'x64'),
        onSelectDlnaDevice: (_) {},
      ),
    );
    await tester.pump();
    expect(cancelled, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(cancelled, isTrue);
  });

  testWidgets(
    'keeps AirPlayButton pinned while scrolling many DLNA rows and disambiguates duplicate friendlyNames via activeDlnaDevice',
    (tester) async {
      final manyDevices = List<DlnaDevice>.generate(
        15,
        (i) => DlnaDevice(
          usn: 'uuid:tv-$i',
          friendlyName: i < 2 ? '小米电视' : '房间电视 $i',
          locationUrl: 'http://192.168.1.${100 + i}:49152/desc.xml',
          avTransportControlUrl:
              'http://192.168.1.${100 + i}:49152/upnp/control',
        ),
      );
      when(
        () => discoveryService.discover(timeout: any(named: 'timeout')),
      ).thenAnswer((_) => Stream.value(manyDevices));
      when(() => dlnaEngine.activeDevice).thenReturn(manyDevices[1]);

      await tester.pumpWidget(
        buildHarness(
          platform: const PlatformInfo(os: 'macos', arch: 'arm64'),
          onSelectDlnaDevice: (_) {},
        ),
      );
      await tester.pumpAndSettle();

      dlnaEvents.add(
        const CastEvent(type: CastEventType.activated, deviceName: '小米电视'),
      );
      await tester.pumpAndSettle();

      // Only manyDevices[1] (activeDlnaDevice) is selected, NOT manyDevices[0] with the same friendlyName.
      final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
      expect(tiles[0].selected, isFalse);
      expect(tiles[1].selected, isTrue);

      final airPlayYBeforeScroll = tester
          .getTopLeft(find.byType(AirPlayButton))
          .dy;
      final dlnaHeaderYBeforeScroll = tester
          .getTopLeft(find.text('局域网电视 / 盒子 (DLNA)'))
          .dy;

      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -250),
      );
      await tester.pumpAndSettle();

      expect(
        tester.getTopLeft(find.byType(AirPlayButton)).dy,
        airPlayYBeforeScroll,
      );
      expect(
        tester.getTopLeft(find.text('局域网电视 / 盒子 (DLNA)')).dy,
        dlnaHeaderYBeforeScroll,
      );
    },
  );
}
