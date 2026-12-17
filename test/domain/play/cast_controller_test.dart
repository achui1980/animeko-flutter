import 'dart:async';

import 'package:animeko_flutter/data/play/airplay_cast_channel.dart';
import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:animeko_flutter/domain/play/cast_controller.dart';
import 'package:animeko_flutter/domain/play/cast_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class MockAirPlayCastChannel extends Mock implements AirPlayCastChannel {}

void main() {
  group('CastController', () {
    late MockAirPlayCastChannel channel;
    late StreamController<CastEvent> eventController;
    late ProviderContainer container;

    setUp(() {
      channel = MockAirPlayCastChannel();
      eventController = StreamController<CastEvent>.broadcast();
      when(() => channel.events).thenAnswer((_) => eventController.stream);
      container = ProviderContainer(
        overrides: [airPlayCastChannelProvider.overrideWith((ref) => channel)],
      );
      addTearDown(container.dispose);
      addTearDown(eventController.close);
    });

    test('build starts in idle state', () {
      final state = container.read(castControllerProvider);
      expect(state.status, CastStatus.idle);
    });

    test(
      'an activated event transitions to casting with the device name',
      () async {
        container.read(castControllerProvider);
        eventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
        );
        await Future<void>.delayed(Duration.zero);

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.casting);
        expect(state.deviceName, '客厅电视');
      },
    );

    test(
      'a deactivated event transitions to idle with the last position',
      () async {
        container.read(castControllerProvider);
        eventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
        );
        await Future<void>.delayed(Duration.zero);
        eventController.add(
          const CastEvent(
            type: CastEventType.deactivated,
            lastPositionMs: 42000,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.idle);
        expect(state.lastKnownPositionMs, 42000);
      },
    );

    test('a failed event transitions to failed with the reason', () async {
      container.read(castControllerProvider);
      eventController.add(
        const CastEvent(type: CastEventType.failed, reason: '播放失败'),
      );
      await Future<void>.delayed(Duration.zero);

      final state = container.read(castControllerProvider);
      expect(state.status, CastStatus.failed);
      expect(state.errorMessage, '播放失败');
    });

    test('a stream error (e.g. malformed native payload) transitions to failed '
        'instead of being silently swallowed', () async {
      container.read(castControllerProvider);
      eventController.addError(
        const FormatException('CastEvent.fromMap: missing "type" field'),
      );
      await Future<void>.delayed(Duration.zero);

      final state = container.read(castControllerProvider);
      expect(state.status, CastStatus.failed);
      expect(state.errorMessage, contains('missing "type" field'));
    });

    test(
      'progress events update positionMs, durationMs, and isPlaying while casting',
      () async {
        container.read(castControllerProvider);
        eventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
        );
        await Future<void>.delayed(Duration.zero);

        eventController.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 90000,
            durationMs: 1440000,
            isPlaying: false,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.casting);
        expect(state.deviceName, '客厅电视');
        expect(state.positionMs, 90000);
        expect(state.durationMs, 1440000);
        expect(state.isPlaying, isFalse);
      },
    );

    test(
      'pickerOpened and pickerClosed events toggle isRoutePickerOpen across states',
      () async {
        container.read(castControllerProvider);
        eventController.add(const CastEvent(type: CastEventType.pickerOpened));
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(castControllerProvider).isRoutePickerOpen,
          isTrue,
        );

        eventController.add(const CastEvent(type: CastEventType.pickerClosed));
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(castControllerProvider).isRoutePickerOpen,
          isFalse,
        );
      },
    );
  });
}
