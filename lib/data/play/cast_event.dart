/// Which kind of native cast lifecycle event fired. Mirrors the cases the
/// `AirPlayCastEngine` and `AirPlayButtonOverlay` native side emit over the
/// `animeko/airplay_cast_events` `EventChannel`.
enum CastEventType {
  activated,
  deactivated,
  failed,
  progress,
  pickerOpened,
  pickerClosed,
}

/// One event from the native AirPlay cast engine.
class CastEvent {
  const CastEvent({
    required this.type,
    this.deviceName,
    this.lastPositionMs,
    this.reason,
    this.positionMs,
    this.durationMs,
    this.isPlaying,
  });

  final CastEventType type;

  /// Populated only when [type] is [CastEventType.activated]. The
  /// Core-Audio-resolved display name of the active AirPlay receiver,
  /// or a fallback string if that lookup failed natively.
  final String? deviceName;

  /// Populated only when [type] is [CastEventType.deactivated]. The cast
  /// `AVPlayer`'s last known position in milliseconds, so local playback
  /// can resume from exactly where casting left off.
  final int? lastPositionMs;

  /// Populated only when [type] is [CastEventType.failed]. A
  /// human-readable description of the native playback failure.
  final String? reason;

  /// Populated when [type] is [CastEventType.progress]: current playback
  /// position of the cast `AVPlayer` in milliseconds.
  final int? positionMs;

  /// Populated when [type] is [CastEventType.progress]: total duration of
  /// the cast `AVPlayerItem` in milliseconds (`0` while indeterminate).
  final int? durationMs;

  /// Populated when [type] is [CastEventType.progress]: whether the cast
  /// `AVPlayer` is actively playing (`timeControlStatus == .playing`).
  final bool? isPlaying;

  /// Parses the raw map payload delivered by the `EventChannel`.
  ///
  /// Throws a [FormatException] with a descriptive message if `'type'` is
  /// missing or not a recognized [CastEventType] value, since this parses
  /// data crossing the Dart/Swift boundary where schema drift (e.g. a new
  /// event type added natively before the Dart side is updated) is a real
  /// risk and should fail loudly rather than with a bare [TypeError] or
  /// [StateError].
  factory CastEvent.fromMap(Map<Object?, Object?> map) {
    final rawType = map['type'];
    if (rawType is! String) {
      throw FormatException(
        'CastEvent.fromMap: missing or non-string "type" field: $rawType',
      );
    }
    CastEventType? type;
    for (final value in CastEventType.values) {
      if (value.name == rawType) {
        type = value;
        break;
      }
    }
    if (type == null) {
      throw FormatException(
        'CastEvent.fromMap: unrecognized "type" value: $rawType',
      );
    }
    return CastEvent(
      type: type,
      deviceName: map['deviceName'] as String?,
      lastPositionMs: map['lastPositionMs'] as int?,
      reason: map['reason'] as String?,
      positionMs: map['positionMs'] as int?,
      durationMs: map['durationMs'] as int?,
      isPlaying: map['isPlaying'] as bool?,
    );
  }
}
