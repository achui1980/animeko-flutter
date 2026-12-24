import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/play/airplay_cast_channel.dart';
import '../../data/play/cast_event.dart';
import '../../data/play/dlna_cast_engine.dart';
import '../../data/play/dlna_models.dart';
import 'cast_state.dart';

part 'cast_controller.g.dart';

/// Unifies AirPlay ([airPlayCastChannelProvider]) and DLNA
/// ([dlnaCastEngineProvider]) lifecycle events and remote playback controls
/// behind a single [CastState] state machine for `PlayerScreen`.
@riverpod
class CastController extends _$CastController {
  bool _switchingToDlna = false;
  DlnaDevice? _lastDlnaDevice;

  @override
  CastState build() {
    // Keep listening to cast lifecycle events across route transitions (e.g.
    // between popping PlayerScreen and pushing the next episode).
    ref.keepAlive();
    _switchingToDlna = false;
    _lastDlnaDevice = null;

    final airPlay = ref.watch(airPlayCastChannelProvider);
    final dlna = ref.watch(dlnaCastEngineProvider);
    final airPlaySubscription = airPlay.events.listen(
      (event) => _onEvent(event, CastBackend.airPlay),
      onError: (Object error, StackTrace stackTrace) =>
          _handleStreamError(error, stackTrace, CastBackend.airPlay),
    );
    final dlnaSubscription = dlna.events.listen(
      (event) => _onEvent(event, CastBackend.dlna),
      onError: (Object error, StackTrace stackTrace) =>
          _handleStreamError(error, stackTrace, CastBackend.dlna),
    );
    ref.onDispose(() {
      airPlaySubscription.cancel();
      dlnaSubscription.cancel();
    });
    return const CastState(status: CastStatus.idle);
  }

  /// Currently connected DLNA device, if any.
  DlnaDevice? get activeDlnaDevice =>
      ref.read(dlnaCastEngineProvider).activeDevice ?? _lastDlnaDevice;

  /// Starts casting [url] to [device] via DLNA, clearing any active AirPlay
  /// session first without letting a transient AirPlay `deactivated` event
  /// clobber the incoming DLNA session.
  Future<void> startDlnaCast({
    required DlnaDevice device,
    required String url,
    String title = '',
    int positionMs = 0,
  }) async {
    final wasAirPlay = state.backend == CastBackend.airPlay;
    _lastDlnaDevice = device;
    if (wasAirPlay) {
      _switchingToDlna = true;
      try {
        await ref.read(airPlayCastChannelProvider).clearPreparedCast();
      } catch (_) {
        // Best-effort cleanup of AirPlay session/staging before switching.
      }
    }

    try {
      await ref
          .read(dlnaCastEngineProvider)
          .startCast(
            device: device,
            url: url,
            title: title,
            positionMs: positionMs,
          );
    } catch (_) {
      _lastDlnaDevice = null;
      if (_switchingToDlna) {
        unawaited(Future<void>.microtask(() => _switchingToDlna = false));
      }
      rethrow;
    }
  }

  /// Starts or switches media on whichever cast backend is currently active
  /// (e.g. seamless episode switch while casting).
  Future<void> startCastOnActiveBackend({
    required String url,
    Map<String, String> headers = const {},
    String title = '',
    int positionMs = 0,
  }) async {
    switch (state.backend) {
      case CastBackend.airPlay:
        await ref
            .read(airPlayCastChannelProvider)
            .startCast(url: url, headers: headers, positionMs: positionMs);
      case CastBackend.dlna:
        final device = activeDlnaDevice;
        if (device == null) return;
        await ref
            .read(dlnaCastEngineProvider)
            .startCast(
              device: device,
              url: url,
              title: title,
              positionMs: positionMs,
            );
      case null:
        return;
    }
  }

  Future<void> play() async {
    switch (state.backend) {
      case CastBackend.airPlay:
        await ref.read(airPlayCastChannelProvider).play();
      case CastBackend.dlna:
        await ref.read(dlnaCastEngineProvider).play();
      case null:
        return;
    }
  }

  Future<void> pause() async {
    switch (state.backend) {
      case CastBackend.airPlay:
        await ref.read(airPlayCastChannelProvider).pause();
      case CastBackend.dlna:
        await ref.read(dlnaCastEngineProvider).pause();
      case null:
        return;
    }
  }

  Future<void> seek(int positionMs) async {
    switch (state.backend) {
      case CastBackend.airPlay:
        await ref.read(airPlayCastChannelProvider).seek(positionMs);
      case CastBackend.dlna:
        await ref.read(dlnaCastEngineProvider).seek(positionMs);
      case null:
        return;
    }
  }

  Future<void> stop() async {
    _switchingToDlna = false;
    switch (state.backend) {
      case CastBackend.airPlay:
        final lastPos = state.positionMs;
        final pickerOpen = state.isRoutePickerOpen;
        await ref.read(airPlayCastChannelProvider).clearPreparedCast();
        if (state.backend == CastBackend.airPlay) {
          state = CastState(
            status: CastStatus.idle,
            lastKnownPositionMs: lastPos,
            isRoutePickerOpen: pickerOpen,
          );
        }
      case CastBackend.dlna:
        _lastDlnaDevice = null;
        await ref.read(dlnaCastEngineProvider).stop(emitDeactivated: true);
      case null:
        return;
    }
  }

  void _onEvent(CastEvent event, CastBackend sourceBackend) {
    switch (event.type) {
      case CastEventType.activated:
        if (sourceBackend == CastBackend.airPlay &&
            state.backend == CastBackend.dlna) {
          _lastDlnaDevice = null;
          unawaited(
            ref.read(dlnaCastEngineProvider).stop(emitDeactivated: false),
          );
        }
        _switchingToDlna = false;
        final preserveProgress =
            state.backend == null || state.backend == sourceBackend;
        state = CastState(
          status: CastStatus.casting,
          backend: sourceBackend,
          deviceName: event.deviceName,
          positionMs: preserveProgress ? state.positionMs : 0,
          durationMs: preserveProgress ? state.durationMs : 0,
          isPlaying: true,
          isRoutePickerOpen: state.isRoutePickerOpen,
        );
      case CastEventType.deactivated:
        if (_switchingToDlna && sourceBackend == CastBackend.airPlay) {
          return;
        }
        if (state.status != CastStatus.casting ||
            state.backend != sourceBackend) {
          return;
        }
        if (sourceBackend == CastBackend.dlna) {
          _lastDlnaDevice = null;
        }
        state = CastState.idle(
          lastKnownPositionMs: event.lastPositionMs,
          isRoutePickerOpen: state.isRoutePickerOpen,
        );
      case CastEventType.failed:
        if (_switchingToDlna && sourceBackend == CastBackend.airPlay) {
          return;
        }
        if (state.backend != null &&
            state.backend != sourceBackend &&
            !(_switchingToDlna && sourceBackend == CastBackend.dlna)) {
          return;
        }
        _switchingToDlna = false;
        if (sourceBackend == CastBackend.dlna) {
          _lastDlnaDevice = null;
        }
        state = CastState(
          status: CastStatus.failed,
          errorMessage: event.reason,
          isRoutePickerOpen: state.isRoutePickerOpen,
        );
      case CastEventType.progress:
        if (_switchingToDlna && sourceBackend == CastBackend.airPlay) {
          return;
        }
        if (state.status != CastStatus.casting ||
            state.backend != sourceBackend) {
          return;
        }
        state = state.copyWith(
          positionMs: event.positionMs ?? state.positionMs,
          durationMs: event.durationMs ?? state.durationMs,
          isPlaying: event.isPlaying ?? state.isPlaying,
        );
      case CastEventType.pickerOpened:
        state = state.copyWith(isRoutePickerOpen: true);
      case CastEventType.pickerClosed:
        state = state.copyWith(isRoutePickerOpen: false);
    }
  }

  /// Converts a stream error (e.g. [CastEvent.fromMap] throwing
  /// [FormatException] on a malformed native payload) into a user-visible
  /// [CastStatus.failed] state unless another backend is actively casting.
  void _handleStreamError(
    Object error,
    StackTrace stackTrace,
    CastBackend sourceBackend,
  ) {
    if (_switchingToDlna && sourceBackend == CastBackend.airPlay) {
      return;
    }
    if (state.backend != null &&
        state.backend != sourceBackend &&
        !(_switchingToDlna && sourceBackend == CastBackend.dlna)) {
      return;
    }
    _switchingToDlna = false;
    state = CastState(
      status: CastStatus.failed,
      errorMessage: error.toString(),
      isRoutePickerOpen: state.isRoutePickerOpen,
    );
  }
}
