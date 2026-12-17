import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

part 'wakelock_service.g.dart';

typedef WakelockAction = Future<void> Function();

/// Thin wrapper around [WakelockPlus] that keeps the screen and system awake
/// during active playback or AirPlay casting, while safely no-oping in
/// unit/widget test environments where platform channels are absent.
class WakelockService {
  WakelockService({WakelockAction? enableFn, WakelockAction? disableFn})
    : _enableFn = enableFn ?? WakelockPlus.enable,
      _disableFn = disableFn ?? WakelockPlus.disable;

  final WakelockAction _enableFn;
  final WakelockAction _disableFn;

  /// Enables screen/system wakelock, swallowing plugin errors in tests.
  Future<void> enable() async {
    try {
      await _enableFn();
    } catch (_) {
      // MissingPluginException or uninitialized platform channel in tests.
    }
  }

  /// Releases screen/system wakelock, swallowing plugin errors in tests.
  Future<void> disable() async {
    try {
      await _disableFn();
    } catch (_) {
      // MissingPluginException or uninitialized platform channel in tests.
    }
  }

  /// Updates wakelock state: stays enabled whenever [isPlaying] OR [isCasting]
  /// is true (since AirPlay pauses the local player while streaming via rqbit
  /// or local proxy, sleeping the Mac would sever casting), and disables only
  /// when paused and not casting.
  Future<void> updateForPlayback({
    required bool isPlaying,
    required bool isCasting,
  }) {
    if (isPlaying || isCasting) {
      return enable();
    }
    return disable();
  }
}

@riverpod
WakelockService wakelockService(Ref ref) => WakelockService();
