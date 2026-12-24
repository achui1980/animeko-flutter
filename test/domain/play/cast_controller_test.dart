import 'dart:async';

import 'package:animeko_flutter/data/play/airplay_cast_channel.dart';
import 'package:animeko_flutter/data/play/cast_event.dart';
import 'package:animeko_flutter/data/play/dlna_cast_engine.dart';
import 'package:animeko_flutter/data/play/dlna_models.dart';
import 'package:animeko_flutter/domain/play/cast_controller.dart';
import 'package:animeko_flutter/domain/play/cast_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class MockAirPlayCastChannel extends Mock implements AirPlayCastChannel {}

class MockDlnaCastEngine extends Mock implements DlnaCastEngine {}

const _sampleDlnaDevice = DlnaDevice(
  usn: 'uuid:living-room-tv::urn:schemas-upnp-org:service:AVTransport:1',
  friendlyName: '客厅小米电视',
  manufacturer: 'Xiaomi',
  modelName: 'MiTV-P1',
  locationUrl: 'http://192.168.1.88:49152/description.xml',
  avTransportControlUrl: 'http://192.168.1.88:49152/upnp/control/AVTransport1',
);

void main() {
  setUpAll(() {
    registerFallbackValue(_sampleDlnaDevice);
  });

  group('CastState', () {
    test('supports value equality, hashCode, and copyWith clearBackend', () {
      const a = CastState(
        status: CastStatus.casting,
        backend: CastBackend.dlna,
        deviceName: '客厅小米电视',
        positionMs: 12000,
        durationMs: 1440000,
        isPlaying: true,
      );
      const b = CastState(
        status: CastStatus.casting,
        backend: CastBackend.dlna,
        deviceName: '客厅小米电视',
        positionMs: 12000,
        durationMs: 1440000,
        isPlaying: true,
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));

      final cleared = a.copyWith(status: CastStatus.idle, clearBackend: true);
      expect(cleared.status, CastStatus.idle);
      expect(cleared.backend, isNull);
      expect(cleared, isNot(equals(a)));
    });
  });

  group('CastController', () {
    late MockAirPlayCastChannel channel;
    late MockDlnaCastEngine dlnaEngine;
    late StreamController<CastEvent> eventController;
    late StreamController<CastEvent> dlnaEventController;
    late ProviderContainer container;

    setUp(() {
      channel = MockAirPlayCastChannel();
      dlnaEngine = MockDlnaCastEngine();
      eventController = StreamController<CastEvent>.broadcast();
      dlnaEventController = StreamController<CastEvent>.broadcast();
      when(() => channel.events).thenAnswer((_) => eventController.stream);
      when(
        () => dlnaEngine.events,
      ).thenAnswer((_) => dlnaEventController.stream);
      container = ProviderContainer(
        overrides: [
          airPlayCastChannelProvider.overrideWith((ref) => channel),
          dlnaCastEngineProvider.overrideWith((ref) => dlnaEngine),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(eventController.close);
      addTearDown(dlnaEventController.close);
    });

    test('build starts in idle state with null backend', () {
      final state = container.read(castControllerProvider);
      expect(state.status, CastStatus.idle);
      expect(state.backend, isNull);
      expect(
        container.read(castControllerProvider.notifier).activeDlnaDevice,
        isNull,
      );
    });

    test(
      'an activated AirPlay event transitions to casting with airPlay backend',
      () async {
        container.read(castControllerProvider);
        eventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅电视'),
        );
        await Future<void>.delayed(Duration.zero);

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.casting);
        expect(state.backend, CastBackend.airPlay);
        expect(state.deviceName, '客厅电视');
        expect(state.isPlaying, isTrue);
      },
    );

    test(
      'a deactivated AirPlay event transitions to idle with the last position',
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
        expect(state.backend, isNull);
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
      expect(state.backend, isNull);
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
      expect(state.backend, isNull);
      expect(state.errorMessage, contains('missing "type" field'));
    });

    test(
      'progress events update positionMs, durationMs, and isPlaying while casting on AirPlay',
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
        expect(state.backend, CastBackend.airPlay);
        expect(state.deviceName, '客厅电视');
        expect(state.positionMs, 90000);
        expect(state.durationMs, 1440000);
        expect(state.isPlaying, isFalse);
      },
    );

    test(
      'pickerOpened and pickerClosed events toggle isRoutePickerOpen across states without altering active backend',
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

        dlnaEventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视'),
        );
        await Future<void>.delayed(Duration.zero);

        eventController.add(const CastEvent(type: CastEventType.pickerOpened));
        await Future<void>.delayed(Duration.zero);
        final duringDlna = container.read(castControllerProvider);
        expect(duringDlna.isRoutePickerOpen, isTrue);
        expect(duringDlna.backend, CastBackend.dlna);
        expect(duringDlna.status, CastStatus.casting);
      },
    );

    test(
      'DLNA activation, progress, deactivation, and failure update CastState with dlna backend',
      () async {
        container.read(castControllerProvider);

        dlnaEventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视'),
        );
        await Future<void>.delayed(Duration.zero);

        var state = container.read(castControllerProvider);
        expect(state.status, CastStatus.casting);
        expect(state.backend, CastBackend.dlna);
        expect(state.deviceName, '客厅小米电视');
        expect(state.isPlaying, isTrue);

        dlnaEventController.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 65000,
            durationMs: 1420000,
            isPlaying: false,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        state = container.read(castControllerProvider);
        expect(state.status, CastStatus.casting);
        expect(state.backend, CastBackend.dlna);
        expect(state.positionMs, 65000);
        expect(state.durationMs, 1420000);
        expect(state.isPlaying, isFalse);

        dlnaEventController.add(
          const CastEvent(
            type: CastEventType.deactivated,
            lastPositionMs: 65000,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        state = container.read(castControllerProvider);
        expect(state.status, CastStatus.idle);
        expect(state.backend, isNull);
        expect(state.lastKnownPositionMs, 65000);

        dlnaEventController.add(
          const CastEvent(type: CastEventType.failed, reason: 'DLNA 设备连接中断'),
        );
        await Future<void>.delayed(Duration.zero);

        state = container.read(castControllerProvider);
        expect(state.status, CastStatus.failed);
        expect(state.backend, isNull);
        expect(state.errorMessage, 'DLNA 设备连接中断');
      },
    );

    test(
      'play, pause, seek, and stop delegate to AirPlayCastChannel when backend is airPlay and ignore trailing deactivated(0)',
      () async {
        when(() => channel.play()).thenAnswer((_) async {});
        when(() => channel.pause()).thenAnswer((_) async {});
        when(() => channel.seek(any())).thenAnswer((_) async {});
        when(() => channel.stopCast()).thenAnswer((_) async {
          // Simulate native AVPlayer emitting deactivated(0) during stopCast.
          eventController.add(
            const CastEvent(type: CastEventType.deactivated, lastPositionMs: 0),
          );
        });

        final notifier = container.read(castControllerProvider.notifier);
        eventController.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        eventController.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 75000,
            durationMs: 1440000,
            isPlaying: true,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        await notifier.play();
        verify(() => channel.play()).called(1);
        verifyNever(() => dlnaEngine.play());

        await notifier.pause();
        verify(() => channel.pause()).called(1);
        verifyNever(() => dlnaEngine.pause());

        await notifier.seek(120000);
        verify(() => channel.seek(120000)).called(1);
        verifyNever(() => dlnaEngine.seek(any()));

        await notifier.stop();
        // Also emit a trailing async deactivated(0) after stop() has completed.
        eventController.add(
          const CastEvent(type: CastEventType.deactivated, lastPositionMs: 0),
        );
        await Future<void>.delayed(Duration.zero);

        verify(() => channel.stopCast()).called(1);
        verifyNever(() => channel.clearPreparedCast());
        verifyNever(
          () => dlnaEngine.stop(emitDeactivated: any(named: 'emitDeactivated')),
        );

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.idle);
        expect(state.backend, isNull);
        expect(state.lastKnownPositionMs, 75000);
      },
    );

    test(
      'play, pause, seek, and stop delegate to DlnaCastEngine when backend is dlna',
      () async {
        when(() => dlnaEngine.play()).thenAnswer((_) async {});
        when(() => dlnaEngine.pause()).thenAnswer((_) async {});
        when(() => dlnaEngine.seek(any())).thenAnswer((_) async {});
        when(() => dlnaEngine.stop(emitDeactivated: true)).thenAnswer((
          _,
        ) async {
          dlnaEventController.add(
            const CastEvent(
              type: CastEventType.deactivated,
              lastPositionMs: 88000,
            ),
          );
        });

        final notifier = container.read(castControllerProvider.notifier);
        dlnaEventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视'),
        );
        await Future<void>.delayed(Duration.zero);

        await notifier.play();
        verify(() => dlnaEngine.play()).called(1);
        verifyNever(() => channel.play());

        await notifier.pause();
        verify(() => dlnaEngine.pause()).called(1);
        verifyNever(() => channel.pause());

        await notifier.seek(88000);
        verify(() => dlnaEngine.seek(88000)).called(1);
        verifyNever(() => channel.seek(any()));

        await notifier.stop();
        await Future<void>.delayed(Duration.zero);
        verify(() => dlnaEngine.stop(emitDeactivated: true)).called(1);
        verifyNever(() => channel.stopCast());
        verifyNever(() => channel.clearPreparedCast());

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.idle);
        expect(state.backend, isNull);
        expect(state.lastKnownPositionMs, 88000);
      },
    );

    test(
      'startCastOnActiveBackend delegates to AirPlayCastChannel when backend is airPlay',
      () async {
        when(
          () => channel.startCast(
            url: any(named: 'url'),
            headers: any(named: 'headers'),
            positionMs: any(named: 'positionMs'),
          ),
        ).thenAnswer((_) async {});

        final notifier = container.read(castControllerProvider.notifier);
        eventController.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        await notifier.startCastOnActiveBackend(
          url: 'https://cdn.example.com/ep2.m3u8',
          headers: const {'Referer': 'https://example.com'},
          title: '第 02 话',
          positionMs: 5000,
        );

        verify(
          () => channel.startCast(
            url: 'https://cdn.example.com/ep2.m3u8',
            headers: const {'Referer': 'https://example.com'},
            positionMs: 5000,
          ),
        ).called(1);
        verifyNever(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        );
      },
    );

    test(
      'startCastOnActiveBackend delegates to DlnaCastEngine with activeDevice when backend is dlna',
      () async {
        when(() => dlnaEngine.activeDevice).thenReturn(_sampleDlnaDevice);
        when(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        ).thenAnswer((_) async {});

        final notifier = container.read(castControllerProvider.notifier);
        dlnaEventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视'),
        );
        await Future<void>.delayed(Duration.zero);

        expect(notifier.activeDlnaDevice, _sampleDlnaDevice);

        await notifier.startCastOnActiveBackend(
          url: 'https://cdn.example.com/ep2.mp4',
          headers: const {'User-Agent': 'AniMeow'},
          title: '第 02 话',
          positionMs: 0,
        );

        verify(
          () => dlnaEngine.startCast(
            device: _sampleDlnaDevice,
            url: 'https://cdn.example.com/ep2.mp4',
            title: '第 02 话',
            positionMs: 0,
          ),
        ).called(1);
        verifyNever(
          () => channel.startCast(
            url: any(named: 'url'),
            headers: any(named: 'headers'),
            positionMs: any(named: 'positionMs'),
          ),
        );
      },
    );

    test(
      'mutual exclusion: startDlnaCast while AirPlay is active clears AirPlay and switches cleanly to dlna without intermediate idle',
      () async {
        final observedStates = <CastState>[];
        container.listen<CastState>(
          castControllerProvider,
          (_, next) => observedStates.add(next),
        );

        eventController.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(castControllerProvider).backend,
          CastBackend.airPlay,
        );
        observedStates.clear();

        when(() => channel.stopCast()).thenAnswer((_) async {
          // Simulate AirPlay emitting deactivated right as stopCast runs.
          eventController.add(
            const CastEvent(type: CastEventType.deactivated, lastPositionMs: 0),
          );
        });
        when(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        ).thenAnswer((_) async {
          dlnaEventController.add(
            const CastEvent(
              type: CastEventType.activated,
              deviceName: '客厅小米电视',
            ),
          );
        });

        await container
            .read(castControllerProvider.notifier)
            .startDlnaCast(
              device: _sampleDlnaDevice,
              url: 'https://cdn.example.com/ep1.mp4',
              title: '第 01 话',
              positionMs: 30000,
            );
        await Future<void>.delayed(Duration.zero);

        // Late AirPlay deactivated/progress events after DLNA is active must also be ignored.
        eventController.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 99999,
            durationMs: 1440000,
            isPlaying: false,
          ),
        );
        eventController.add(
          const CastEvent(
            type: CastEventType.deactivated,
            lastPositionMs: 31000,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        verify(() => channel.stopCast()).called(1);
        verifyNever(() => channel.clearPreparedCast());
        verify(
          () => dlnaEngine.startCast(
            device: _sampleDlnaDevice,
            url: 'https://cdn.example.com/ep1.mp4',
            title: '第 01 话',
            positionMs: 30000,
          ),
        ).called(1);

        expect(
          observedStates.any((s) => s.status == CastStatus.idle),
          isFalse,
          reason: 'State must not drop to idle during AirPlay -> DLNA switch',
        );
        final finalState = container.read(castControllerProvider);
        expect(finalState.status, CastStatus.casting);
        expect(finalState.backend, CastBackend.dlna);
        expect(finalState.deviceName, '客厅小米电视');
        expect(finalState.positionMs, 0);
      },
    );

    test(
      'mutual exclusion: startDlnaCast failure while AirPlay was active processes DLNA failed cleanly',
      () async {
        eventController.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        when(() => channel.stopCast()).thenAnswer((_) async {
          eventController.add(
            const CastEvent(
              type: CastEventType.deactivated,
              lastPositionMs: 15000,
            ),
          );
        });
        when(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        ).thenAnswer((_) async {
          dlnaEventController.add(
            const CastEvent(
              type: CastEventType.failed,
              reason: 'DLNA 投屏启动失败：timeout',
            ),
          );
          throw Exception('timeout');
        });

        await expectLater(
          container
              .read(castControllerProvider.notifier)
              .startDlnaCast(
                device: _sampleDlnaDevice,
                url: 'https://cdn.example.com/ep1.mp4',
              ),
          throwsException,
        );
        await Future<void>.delayed(Duration.zero);

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.failed);
        expect(state.backend, isNull);
        expect(state.errorMessage, 'DLNA 投屏启动失败：timeout');
      },
    );

    test(
      'mutual exclusion: AirPlay activated while DLNA is active silently stops DLNA and switches to airPlay',
      () async {
        container.read(castControllerProvider);
        when(
          () => dlnaEngine.stop(emitDeactivated: false),
        ).thenAnswer((_) async {});

        dlnaEventController.add(
          const CastEvent(type: CastEventType.activated, deviceName: '客厅小米电视'),
        );
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(castControllerProvider).backend,
          CastBackend.dlna,
        );

        eventController.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await Future<void>.delayed(Duration.zero);

        // Late DLNA progress/deactivated events must be ignored while AirPlay is active.
        dlnaEventController.add(
          const CastEvent(
            type: CastEventType.progress,
            positionMs: 55000,
            durationMs: 1440000,
            isPlaying: false,
          ),
        );
        dlnaEventController.add(
          const CastEvent(
            type: CastEventType.deactivated,
            lastPositionMs: 55000,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        verify(() => dlnaEngine.stop(emitDeactivated: false)).called(1);
        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.casting);
        expect(state.backend, CastBackend.airPlay);
        expect(state.deviceName, 'Apple TV');
        expect(state.positionMs, 0);
        expect(state.isPlaying, isTrue);
      },
    );

    test(
      'play, pause, seek, stop, and startCastOnActiveBackend are no-ops when idle',
      () async {
        final notifier = container.read(castControllerProvider.notifier);
        await notifier.play();
        await notifier.pause();
        await notifier.seek(10000);
        await notifier.stop();
        await notifier.startCastOnActiveBackend(
          url: 'https://cdn.example.com/ep1.mp4',
        );

        verifyNever(() => channel.play());
        verifyNever(() => channel.pause());
        verifyNever(() => channel.seek(any()));
        verifyNever(() => channel.stopCast());
        verifyNever(() => channel.clearPreparedCast());
        verifyNever(
          () => channel.startCast(
            url: any(named: 'url'),
            headers: any(named: 'headers'),
            positionMs: any(named: 'positionMs'),
          ),
        );
        verifyNever(() => dlnaEngine.play());
        verifyNever(() => dlnaEngine.pause());
        verifyNever(() => dlnaEngine.seek(any()));
        verifyNever(
          () => dlnaEngine.stop(emitDeactivated: any(named: 'emitDeactivated')),
        );
        verifyNever(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        );
      },
    );

    test(
      'defensive cleanup: gates activeDlnaDevice on active DLNA casting, clears _lastDlnaDevice on stream error, and transitions synchronous AirPlay->DLNA startCast throws to failed',
      () async {
        when(() => dlnaEngine.activeDevice).thenReturn(null);
        when(() => channel.stopCast()).thenAnswer((_) async {});
        when(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        ).thenAnswer((_) async {
          dlnaEventController.add(
            const CastEvent(
              type: CastEventType.activated,
              deviceName: '客厅小米电视',
            ),
          );
        });

        final notifier = container.read(castControllerProvider.notifier);
        await notifier.startDlnaCast(
          device: _sampleDlnaDevice,
          url: 'https://cdn.example.com/ep1.mp4',
        );
        await Future<void>.delayed(Duration.zero);
        expect(notifier.activeDlnaDevice, _sampleDlnaDevice);

        // Stream error on DLNA clears _lastDlnaDevice and gates activeDlnaDevice to null.
        dlnaEventController.addError(StateError('malformed dlna event'));
        await Future<void>.delayed(Duration.zero);
        expect(
          container.read(castControllerProvider).status,
          CastStatus.failed,
        );
        expect(notifier.activeDlnaDevice, isNull);

        // Activate AirPlay, then simulate dlnaEngine.startCast throwing synchronously WITHOUT emitting failed.
        eventController.add(
          const CastEvent(
            type: CastEventType.activated,
            deviceName: 'Apple TV',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(notifier.activeDlnaDevice, isNull);

        when(
          () => dlnaEngine.startCast(
            device: any(named: 'device'),
            url: any(named: 'url'),
            title: any(named: 'title'),
            positionMs: any(named: 'positionMs'),
          ),
        ).thenThrow(StateError('sync soap error'));

        await expectLater(
          notifier.startDlnaCast(
            device: _sampleDlnaDevice,
            url: 'https://cdn.example.com/ep1.mp4',
            positionMs: 48000,
          ),
          throwsStateError,
        );
        await Future<void>.delayed(Duration.zero);

        final state = container.read(castControllerProvider);
        expect(state.status, CastStatus.failed);
        expect(state.backend, isNull);
        expect(state.errorMessage, contains('sync soap error'));
        expect(state.lastKnownPositionMs, 48000);
        expect(notifier.activeDlnaDevice, isNull);
      },
    );
  });
}
