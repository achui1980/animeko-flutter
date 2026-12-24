import 'package:animeko_flutter/data/play/android_multicast_channel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidMulticastChannel', () {
    const methodChannel = MethodChannel('animeko/android_multicast');
    final calls = <String>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, (call) async {
            calls.add(call.method);
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(methodChannel, null);
    });

    test('invokes acquire and release when platform is Android', () async {
      final channel = AndroidMulticastChannel(
        channel: methodChannel,
        isAndroid: () => true,
      );

      await channel.acquire();
      await channel.release();

      expect(calls, ['acquire', 'release']);
    });

    test('is a no-op when platform is not Android', () async {
      final channel = AndroidMulticastChannel(
        channel: methodChannel,
        isAndroid: () => false,
      );

      await channel.acquire();
      await channel.release();

      expect(calls, isEmpty);
    });

    test(
      'fails open silently on MissingPluginException or PlatformException',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, (call) async {
              throw PlatformException(code: 'ERR', message: 'unavailable');
            });
        final channel = AndroidMulticastChannel(
          channel: methodChannel,
          isAndroid: () => true,
        );

        await expectLater(channel.acquire(), completes);
        await expectLater(channel.release(), completes);

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(methodChannel, null);

        await expectLater(channel.acquire(), completes);
        await expectLater(channel.release(), completes);
      },
    );
  });
}
