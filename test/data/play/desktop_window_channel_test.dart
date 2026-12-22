import 'package:animeko_flutter/data/play/desktop_window_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopWindowChannel', () {
    const methodChannel = MethodChannel('animeko/desktop_window');
    late List<MethodCall> calls;
    bool mockIsMini = false;

    setUp(() {
      calls = [];
      mockIsMini = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            calls.add(call);
            if (call.method == 'isMiniPlayer') {
              return mockIsMini;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
    });

    test(
      'enterMiniPlayer invokes channel with default 420x236 dimensions',
      () async {
        final channel = DesktopWindowChannel(isSupported: true);
        await channel.enterMiniPlayer();

        expect(calls, hasLength(1));
        expect(calls.single.method, 'enterMiniPlayer');
        expect(calls.single.arguments, {'width': 420.0, 'height': 236.0});
      },
    );

    test('enterMiniPlayer forwards custom width and height', () async {
      final channel = DesktopWindowChannel(isSupported: true);
      await channel.enterMiniPlayer(width: 320, height: 180);

      expect(calls, hasLength(1));
      expect(calls.single.method, 'enterMiniPlayer');
      expect(calls.single.arguments, {'width': 320.0, 'height': 180.0});
    });

    test('exitMiniPlayer invokes channel with no arguments', () async {
      final channel = DesktopWindowChannel(isSupported: true);
      await channel.exitMiniPlayer();

      expect(calls, hasLength(1));
      expect(calls.single.method, 'exitMiniPlayer');
      expect(calls.single.arguments, isNull);
    });

    test('startWindowDrag invokes channel with no arguments', () async {
      final channel = DesktopWindowChannel(isSupported: true);
      await channel.startWindowDrag();

      expect(calls, hasLength(1));
      expect(calls.single.method, 'startWindowDrag');
      expect(calls.single.arguments, isNull);
    });

    test('isMiniPlayer returns boolean from native channel', () async {
      final channel = DesktopWindowChannel(isSupported: true);
      expect(await channel.isMiniPlayer(), isFalse);

      mockIsMini = true;
      expect(await channel.isMiniPlayer(), isTrue);
      expect(calls.map((c) => c.method).toList(), [
        'isMiniPlayer',
        'isMiniPlayer',
      ]);
    });

    test(
      'short-circuits without invoking channel when isSupported is false',
      () async {
        final channel = DesktopWindowChannel(isSupported: false);
        expect(channel.isSupported, isFalse);

        await channel.enterMiniPlayer();
        await channel.exitMiniPlayer();
        await channel.startWindowDrag();
        final isMini = await channel.isMiniPlayer();

        expect(isMini, isFalse);
        expect(calls, isEmpty);
      },
    );

    test(
      'gracefully swallows MissingPluginException when native handler is unregistered',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, null);

        final channel = DesktopWindowChannel(isSupported: true);
        await channel.enterMiniPlayer();
        await channel.exitMiniPlayer();
        await channel.startWindowDrag();
        expect(await channel.isMiniPlayer(), isFalse);
      },
    );

    test('desktopWindowChannelProvider stays alive across reads', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final first = container.read(desktopWindowChannelProvider);
      final second = container.read(desktopWindowChannelProvider);
      expect(identical(first, second), isTrue);
    });
  });
}
