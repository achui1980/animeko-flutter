/// Which phase of the cast lifecycle the app is currently in.
enum CastStatus { idle, casting, failed }

/// Which underlying cast transport owns the active session.
enum CastBackend { airPlay, dlna }

/// Current unified cast state across AirPlay and DLNA backends, managed by
/// `CastController`.
class CastState {
  const CastState({
    this.status = CastStatus.idle,
    this.backend,
    this.deviceName,
    this.errorMessage,
    this.lastKnownPositionMs,
    this.positionMs = 0,
    this.durationMs = 0,
    this.isPlaying = false,
    this.isRoutePickerOpen = false,
  });

  const CastState.idle({
    int? lastKnownPositionMs,
    bool isRoutePickerOpen = false,
  }) : this(
         status: CastStatus.idle,
         lastKnownPositionMs: lastKnownPositionMs,
         isRoutePickerOpen: isRoutePickerOpen,
       );

  final CastStatus status;

  /// Active cast backend while [status] is [CastStatus.casting]; `null` when
  /// [CastStatus.idle] or [CastStatus.failed].
  final CastBackend? backend;

  /// Populated while [status] is [CastStatus.casting]: the display name of the
  /// connected AirPlay or DLNA receiver.
  final String? deviceName;

  /// Populated while [status] is [CastStatus.failed]: a user-facing
  /// description of why cast playback failed, used in the `SnackBar` shown by
  /// `PlayerScreen`.
  final String? errorMessage;

  /// Populated on the [CastStatus.idle] instance that follows a `deactivated`
  /// event or `stop()`: the receiver's last reported position in milliseconds,
  /// so `PlayerScreen` can resume local playback at that exact position.
  final int? lastKnownPositionMs;

  /// Live playback position (milliseconds) of the active cast session.
  final int positionMs;

  /// Total duration (milliseconds) of the active cast media item.
  final int durationMs;

  /// Whether the active cast receiver is currently playing.
  final bool isPlaying;

  /// Whether macOS's native `AVRoutePickerView` device popover is open.
  final bool isRoutePickerOpen;

  CastState copyWith({
    CastStatus? status,
    CastBackend? backend,
    bool clearBackend = false,
    String? deviceName,
    String? errorMessage,
    int? lastKnownPositionMs,
    int? positionMs,
    int? durationMs,
    bool? isPlaying,
    bool? isRoutePickerOpen,
  }) {
    return CastState(
      status: status ?? this.status,
      backend: clearBackend ? null : (backend ?? this.backend),
      deviceName: deviceName ?? this.deviceName,
      errorMessage: errorMessage ?? this.errorMessage,
      lastKnownPositionMs: lastKnownPositionMs ?? this.lastKnownPositionMs,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      isPlaying: isPlaying ?? this.isPlaying,
      isRoutePickerOpen: isRoutePickerOpen ?? this.isRoutePickerOpen,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CastState &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          backend == other.backend &&
          deviceName == other.deviceName &&
          errorMessage == other.errorMessage &&
          lastKnownPositionMs == other.lastKnownPositionMs &&
          positionMs == other.positionMs &&
          durationMs == other.durationMs &&
          isPlaying == other.isPlaying &&
          isRoutePickerOpen == other.isRoutePickerOpen;

  @override
  int get hashCode => Object.hash(
    status,
    backend,
    deviceName,
    errorMessage,
    lastKnownPositionMs,
    positionMs,
    durationMs,
    isPlaying,
    isRoutePickerOpen,
  );
}
