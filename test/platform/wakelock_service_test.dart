import 'package:animeko_flutter/platform/wakelock_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WakelockService', () {
    test('enables wakelock when video is playing locally', () async {
      final calls = <String>[];
      final service = WakelockService(
        enableFn: () async => calls.add('enable'),
        disableFn: () async => calls.add('disable'),
      );

      await service.updateForPlayback(isPlaying: true, isCasting: false);

      expect(calls, ['enable']);
    });

    test(
      'keeps wakelock enabled while AirPlay casting even when local player is paused',
      () async {
        final calls = <String>[];
        final service = WakelockService(
          enableFn: () async => calls.add('enable'),
          disableFn: () async => calls.add('disable'),
        );

        await service.updateForPlayback(isPlaying: false, isCasting: true);

        expect(calls, ['enable']);
      },
    );

    test('disables wakelock when paused and not casting', () async {
      final calls = <String>[];
      final service = WakelockService(
        enableFn: () async => calls.add('enable'),
        disableFn: () async => calls.add('disable'),
      );

      await service.updateForPlayback(isPlaying: false, isCasting: false);

      expect(calls, ['disable']);
    });

    test(
      'swallows MissingPluginException and arbitrary errors gracefully',
      () async {
        final throwingService = WakelockService(
          enableFn: () async => throw MissingPluginException('no plugin'),
          disableFn: () async => throw PlatformException(code: 'ERR'),
        );

        await expectLater(throwingService.enable(), completes);
        await expectLater(throwingService.disable(), completes);
        await expectLater(
          throwingService.updateForPlayback(isPlaying: true, isCasting: false),
          completes,
        );
        await expectLater(
          throwingService.updateForPlayback(isPlaying: false, isCasting: false),
          completes,
        );
      },
    );

    test(
      'default WakelockPlus integration does not throw in test environment',
      () async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        final service = container.read(wakelockServiceProvider);
        await expectLater(service.enable(), completes);
        await expectLater(service.disable(), completes);
      },
    );
  });
}
